/// The card of one trip in My trips: the route, when, where it stands, and
/// what is waiting on it.
library;

import 'package:flutter/material.dart';

import '../../design/components/primitives.dart';
import '../../design/components/route.dart';
import '../../design/components/status.dart';
import '../../design/identity.dart';
import '../../design/tokens.dart';
import '../../l10n/app_localizations.dart';
import 'status_copy.dart';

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

    return TicketCard(
      onTap: onTap,
      top: Column(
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
        ],
      ),
      bottom: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (final item in missing) ...[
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
    );
  }
}
