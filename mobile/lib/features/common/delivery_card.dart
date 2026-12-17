/// The card that represents one delivery, everywhere it appears.
///
/// Home, Deliveries and search results all show the same object, so they show
/// the same card. That is not laziness — a user who learns to read this card
/// once should not have to relearn it a screen later.
///
/// The card answers four questions, in this order, because that is the order
/// people ask them:
///
/// 1. **Where?** The route, on one line, with the arrow that mirrors in
///    Arabic.
/// 2. **What state?** A pill with a word, an icon and a tone — never a bare
///    colour.
/// 3. **Who with, and for how much?** The counterparty and the agreed money,
///    labelled from *this* viewer's side: a sender sees what they pay, a
///    traveller sees what they earn. Same deal, two true sentences.
/// 4. **Does it need me?** An accent edge and an explicit line, only when the
///    server says the next move is this user's.
///
/// It is drawn as a boarding pass — notched sides, a dashed perforation
/// separating the route from the money — because that is the ShipTrip
/// vocabulary for "one journey, one document". The notch sits exactly on the
/// perforation, so the two read as the same tear line rather than as two
/// unrelated decorations.
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/app_state.dart';
import '../../core/money/money.dart';
import '../../design/components/images.dart';
import '../../design/components/money.dart';
import '../../design/components/primitives.dart';
import '../../design/components/route.dart';
import '../../design/components/status.dart';
import '../../design/identity.dart';
import '../../design/tokens.dart';
import '../../domain/deal.dart';
import '../../domain/delivery_request.dart' show ItemCategory;
import '../../domain/money_perspective.dart';
import '../../l10n/app_localizations.dart';
import '../../design/typography.dart';
import 'formatters.dart';
import 'next_step.dart';
import 'status_copy.dart';

/// Where the notch bites into the card's sides.
///
/// Tuned to land on the dashed perforation for a card of typical height. It
/// is a fraction rather than a pixel offset so it tracks the card as the
/// system font scale grows the rows above and below it.
const _notchAt = 0.58;

class DeliveryCard extends StatelessWidget {
  const DeliveryCard({
    required this.deal,
    required this.viewerId,
    required this.onTap,
    this.fromLabel,
    this.toLabel,
    this.counterpartyName,
    this.needsYou = false,
    this.needsYouLabel,
    super.key,
  });

  final Deal deal;
  final int viewerId;
  final VoidCallback onTap;

  /// Coarse city labels for the route. Callers pass the Deal's
  /// `pickupCity`/`deliveryCity`, or a match/request row's own labels.
  final String? fromLabel;
  final String? toLabel;

  /// The other party's name. The Deal projection carries ids only, so a caller
  /// that has the Match passes it and a caller that does not omits the line
  /// rather than printing an id at a human.
  final String? counterpartyName;

  /// Server-derived. Never a guess made in this widget.
  final bool needsYou;
  final String? needsYouLabel;

  @override
  Widget build(BuildContext context) {
    final l = L.of(context);
    final c = context.colors;
    final text = Theme.of(context).textTheme;

    final perspective = deal.moneyPerspectiveFor(viewerId);
    final isSender = perspective == MoneyPerspective.sender;
    final status = dealStatusCopy(
      context,
      deal.status,
      viewerIsSender: isSender,
    );

    // Same deal, two true sentences. A sender's number is what leaves their
    // account; a traveller's is what arrives in theirs. Showing either party
    // the other's figure is a small lie that compounds.
    final Money? amount = perspective == null
        ? null
        : deal.terms?.totalFor(perspective);
    final amountLabel = isSender ? l.moneyYouPay : l.moneyYouReceive;

    return BoardingCard(
      onTap: onTap,
      accent: needsYou ? c.attention : null,
      notchAt: _notchAt,
      padding: AppSpace.cardPadding,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: AppSpace.sm,
            runSpacing: AppSpace.xs,
            children: [
              Text(
                (isSender ? l.deliveryCardSending : l.deliveryCardCarrying)
                    .toUpperCase(),
                style: AppTypography.eyebrow(context, color: c.textTertiary),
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

          if (fromLabel != null &&
              fromLabel!.isNotEmpty &&
              toLabel != null &&
              toLabel!.isNotEmpty)
            RouteSummary(from: fromLabel!, to: toLabel!)
          else
            Text(
              l.deliveriesTitle,
              style: text.titleSmall,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),

          const SizedBox(height: AppSpace.lg),
          // The tear line. Everything above it is the journey; everything
          // below is the agreement.
          const DashedDivider(),
          const SizedBox(height: AppSpace.lg),

          Row(
            children: [
              if (counterpartyName != null)
                Expanded(
                  child: Text(
                    l.deliveryCardWith(counterpartyName!),
                    style: text.bodyMedium?.copyWith(color: c.textSecondary),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                )
              else
                const Spacer(),
              if (amount != null) ...[
                const SizedBox(width: AppSpace.md),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Text(
                      amountLabel,
                      style: text.bodyMedium?.copyWith(color: c.textSecondary),
                    ),
                    const SizedBox(height: AppSpace.xs),
                    MoneyText(amount, semanticPrefix: amountLabel),
                  ],
                ),
              ],
            ],
          ),

          if (needsYou && needsYouLabel != null) ...[
            const SizedBox(height: AppSpace.md),
            Row(
              children: [
                Icon(
                  Icons.arrow_forward_rounded,
                  size: AppIconSize.small,
                  color: c.attention,
                ),
                const SizedBox(width: AppSpace.sm),
                Expanded(
                  child: Text(
                    needsYouLabel!,
                    style: text.labelMedium?.copyWith(color: c.attention),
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

/// A compact row for a journey, used on the traveller's home and in
/// Deliveries.
class JourneyCard extends StatelessWidget {
  const JourneyCard({
    required this.fromLabel,
    required this.toLabel,
    required this.status,
    required this.legCount,
    required this.onTap,
    this.departureLabel,
    this.capacityKg,
    this.legsNeedingProof = 0,
    super.key,
  });

  final String fromLabel;
  final String toLabel;
  final StatusCopy status;
  final int legCount;
  final VoidCallback onTap;
  final String? departureLabel;
  final double? capacityKg;

  /// Flight legs whose proof the server has not approved. A journey with any
  /// of these cannot go live, so it is the single most useful thing to say.
  final int legsNeedingProof;

  @override
  Widget build(BuildContext context) {
    final l = L.of(context);
    final c = context.colors;
    final text = Theme.of(context).textTheme;

    return BoardingCard(
      onTap: onTap,
      accent: legsNeedingProof > 0 ? c.attention : null,
      notchAt: _notchAt,
      padding: AppSpace.cardPadding,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: AppSpace.sm,
            runSpacing: AppSpace.xs,
            children: [
              Text(
                l.journeyLegCount(legCount).toUpperCase(),
                style: AppTypography.eyebrow(context, color: c.textTertiary),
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
          RouteSummary(from: fromLabel, to: toLabel),
          const SizedBox(height: AppSpace.lg),
          const DashedDivider(),
          const SizedBox(height: AppSpace.lg),
          Row(
            children: [
              if (departureLabel != null)
                Expanded(
                  child: Text(
                    departureLabel!,
                    style: text.bodyMedium?.copyWith(color: c.textSecondary),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                )
              else
                const Spacer(),
              if (capacityKg != null)
                Text(
                  formatCapacity(context, capacityKg),
                  style: text.bodyMedium?.copyWith(color: c.textSecondary),
                ),
            ],
          ),
          if (legsNeedingProof > 0) ...[
            const SizedBox(height: AppSpace.md),
            Row(
              children: [
                Icon(
                  Icons.upload_file_rounded,
                  size: AppIconSize.small,
                  color: c.attention,
                ),
                const SizedBox(width: AppSpace.sm),
                Expanded(
                  child: Text(
                    l.journeyProofNeeded(legsNeedingProof),
                    style: text.labelMedium?.copyWith(color: c.attention),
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
    this.actionLabel,
    this.onAction,
    super.key,
  });

  final String title;
  final ItemCategory category;
  final VoidCallback onTap;

  /// The human sentence for where this parcel stands, from `dealSituation`
  /// after a deal or from the request itself before one.
  final String situation;

  /// The parcel photo already loaded this session, when there is one.
  final int? requestId;
  final int? photoMediaId;

  final String? fromLabel;
  final String? toLabel;
  final double? weightKg;
  final String? travelerName;

  final String? actionLabel;
  final VoidCallback? onAction;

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
    final hasFacts =
        weight.isNotEmpty || (travelerName != null && travelerName!.isNotEmpty);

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
                            if (travelerName != null &&
                                travelerName!.isNotEmpty)
                              Text(
                                l.parcelCardTraveler(travelerName!),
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
            Text(situation, style: text.bodyMedium),
            if (actionLabel != null && onAction != null) ...[
              const SizedBox(height: AppSpace.md),
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: AppButton(
                  label: actionLabel!,
                  expand: false,
                  onPressed: onAction,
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
