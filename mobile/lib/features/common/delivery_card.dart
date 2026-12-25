/// The card of one parcel in My parcels.
///
/// A card answers, in this order: what and where, how far along it is (four
/// steps the eye reads at once), where it stands for this viewer in words,
/// and the one thing to do next. All of it is read from the shared next step
/// (`next_step.dart`), so every list says the same thing.
library;

import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/app_state.dart';
import '../../design/components/images.dart';
import '../../design/components/primitives.dart';
import '../../design/components/route.dart';
import '../../design/components/status.dart';
import '../../design/components/trip.dart';
import '../../design/icons.dart';
import '../../design/identity.dart';
import '../../design/tokens.dart';
import '../../domain/delivery_request.dart' show ItemCategory;
import '../../domain/find_travelers.dart' show TravelerRating;
import '../../l10n/app_localizations.dart';
import '../requests/product_editor.dart' show parcelCategoryIcon;
import 'formatters.dart';
import 'next_step.dart';
import 'status_copy.dart';

/// One parcel, before or after a traveler is booked.
///
/// While it moves, the card is a ticket with the four steps on it. When it
/// cannot move (unpaid, under review, closed), the steps give way to the
/// reason. The card opens what it describes; the button performs the next
/// action without the detour.
class ParcelCard extends StatelessWidget {
  const ParcelCard({
    required this.title,
    required this.category,
    required this.onTap,
    required this.situation,
    this.progress,
    this.requestId,
    this.photoMediaId,
    this.fromLabel,
    this.toLabel,
    this.fromCountry,
    this.toCountry,
    this.weightKg,
    this.legTime,
    this.person,
    this.personRating,
    this.personDeliveries,
    this.personVerified,
    this.actionLabel,
    this.onAction,
    this.onMessage,
    super.key,
  });

  final String title;
  final ItemCategory category;
  final VoidCallback onTap;

  /// Where this parcel stands: from `dealSituationCopy` after a deal or from
  /// the request itself before one.
  final StatusCopy situation;

  /// How far along it is; null when it is not moving.
  final ParcelProgress? progress;

  /// The parcel photo request id and media id, when known.
  final int? requestId;
  final int? photoMediaId;

  final String? fromLabel;
  final String? toLabel;
  final String? fromCountry;
  final String? toCountry;
  final double? weightKg;
  final String? legTime;

  /// The line naming the other party, already written out.
  final String? person;
  final TravelerRating? personRating;
  final int? personDeliveries;
  final bool? personVerified;

  final String? actionLabel;
  final VoidCallback? onAction;

  /// Opens the conversation with the other party; null hides the icon.
  final VoidCallback? onMessage;

  @override
  Widget build(BuildContext context) {
    final l = L.of(context);
    final c = context.colors;
    final text = Theme.of(context).textTheme;
    final quiet = text.bodySmall?.copyWith(color: c.textSecondary);

    final from = fromLabel ?? '';
    final to = toLabel ?? '';
    final weight = formatWeight(context, weightKg);

    final head = Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        ParcelThumb(
          requestId: requestId,
          mediaId: photoMediaId,
          category: category,
        ),
        const SizedBox(width: AppSpace.md),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.baseline,
                textBaseline: TextBaseline.alphabetic,
                children: [
                  Expanded(
                    child: Text(
                      title,
                      style: text.titleMedium,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  if (weight.isNotEmpty) ...[
                    const SizedBox(width: AppSpace.sm),
                    Text(weight, style: quiet),
                  ],
                ],
              ),
              const SizedBox(height: AppSpace.xs),
              if (from.isNotEmpty && to.isNotEmpty)
                RouteSummary(
                  from: from,
                  to: to,
                  fromCountry: fromCountry,
                  toCountry: toCountry,
                  style: text.bodyMedium,
                )
              else
                Text(l.requestRouteNotRecorded, style: quiet),
              if (legTime != null && legTime!.isNotEmpty) ...[
                const SizedBox(height: AppSpace.xs),
                Text(legTime!, style: quiet),
              ],
              if (person != null && person!.isNotEmpty) ...[
                const SizedBox(height: AppSpace.xs),
                PersonTrustLine(
                  name: person!,
                  rating: personRating,
                  deliveries: personDeliveries,
                  verified: personVerified,
                  style: quiet,
                ),
              ],
            ],
          ),
        ),
      ],
    );

    final hasAction = actionLabel != null && onAction != null;
    final moving = progress;
    if (moving == null) {
      return AppCard(
        onTap: onTap,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            head,
            const SizedBox(height: AppSpace.md),
            const Divider(),
            const SizedBox(height: AppSpace.md),
            _StatusLine(situation),
            if (hasAction) ...[
              const SizedBox(height: AppSpace.md),
              AppButton(label: actionLabel!, onPressed: onAction),
            ],
          ],
        ),
      );
    }

    final message = onMessage;
    return TicketCard(
      onTap: onTap,
      top: head,
      bottom: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Four words share the width, so they stop growing before they break;
          // the line under them says where the parcel stands at full size.
          MediaQuery.withClampedTextScaling(
            maxScaleFactor: 1.15,
            child: StepRail(
              done: moving.done,
              moving: moving.moving,
              steps: [
                RailStep(label: l.parcelRailPosted),
                moving == ParcelProgress.searching
                    ? RailStep(
                        label: l.parcelRailSearching,
                        activeIcon: Icons.search_rounded,
                      )
                    : RailStep(label: l.parcelRailTravelerFound),
                RailStep(
                  label: l.parcelRailOnTheWay,
                  activeIcon: Icons.flight_rounded,
                ),
                RailStep(label: l.parcelRailDelivered),
              ],
            ),
          ),
          const SizedBox(height: AppSpace.md),
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: AppSpace.md,
            runSpacing: AppSpace.sm,
            children: [
              if (situation.tone == StatusTone.action)
                StatusPill(
                  label: situation.label,
                  tone: situation.tone,
                  icon: situation.icon,
                  glyph: situation.glyph,
                  compact: true,
                )
              else
                Text(situation.label, style: text.titleSmall),
              if (hasAction || message != null)
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (message != null)
                      AppIconButton(
                        icon: Icons.forum_outlined,
                        label: l.dealOpenChat,
                        onPressed: message,
                      ),
                    if (hasAction)
                      Flexible(
                        child: AppButton(
                          label: actionLabel!,
                          variant: AppButtonVariant.secondary,
                          expand: false,
                          onPressed: onAction,
                        ),
                      ),
                  ],
                ),
            ],
          ),
        ],
      ),
    );
  }
}

/// How far a parcel is along its four steps.
enum ParcelProgress {
  searching(1, moving: true),
  travelerFound(2),
  onTheWay(2, moving: true),
  delivered(4);

  const ParcelProgress(this.done, {this.moving = false});

  final int done;
  final bool moving;

  /// Null when a problem or an ending stopped it.
  static ParcelProgress? ofDeal(DealNextStep step) => switch (step.stage) {
    DeliveryStage.awaitingConfirmation ||
    DeliveryStage.toCollect => travelerFound,
    DeliveryStage.inPossession => onTheWay,
    DeliveryStage.delivered => delivered,
    DeliveryStage.issue || DeliveryStage.closed => null,
  };
}

/// Why a parcel is standing still, in its own colour and with its own icon.
class _StatusLine extends StatelessWidget {
  const _StatusLine(this.status);

  final StatusCopy status;

  @override
  Widget build(BuildContext context) {
    final color = StatusStyle.of(context, status.tone).accent;
    return Row(
      children: [
        Icon(status.icon, size: AppIconSize.medium, color: color),
        const SizedBox(width: AppSpace.sm),
        Expanded(
          child: Text(
            status.label,
            style: Theme.of(
              context,
            ).textTheme.titleSmall?.copyWith(color: color),
          ),
        ),
      ],
    );
  }
}

/// The parcel's own photo, with its kind in the corner; the kind alone while
/// there is no photo.
class ParcelThumb extends ConsumerWidget {
  const ParcelThumb({
    required this.category,
    this.requestId,
    this.mediaId,
    this.size = 56,
    this.showKind = true,
    super.key,
  });

  final ItemCategory category;

  /// The small drawing of the kind on the photo's corner.
  final bool showKind;

  final int? requestId;

  /// The request's item photo id. Lazy lists pass this only for rows being
  /// built on screen.
  final int? mediaId;
  final double size;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.colors;
    final photoId =
        mediaId ??
        ref.watch(seenParcelPhotosProvider.select((seen) => seen[requestId]));
    final photo = requestId == null || photoId == null
        ? null
        : ref
              .watch(
                parcelPhotoProvider((
                  requestId: requestId!,
                  mediaId: photoId,
                  small: true,
                )),
              )
              .value;
    final fallback = Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: c.surfaceSunken,
        borderRadius: AppRadius.rMd,
      ),
      child: CategoryIcon(
        category,
        size: math.max(AppIconSize.large, size * 0.4),
      ),
    );
    if (photo == null) return fallback;
    return Stack(
      clipBehavior: Clip.none,
      children: [
        ClipRRect(
          borderRadius: AppRadius.rMd,
          child: Image.file(
            photo,
            width: size,
            height: size,
            fit: BoxFit.cover,
            cacheWidth: decodeWidthFor(context, size),
            errorBuilder: (_, _, _) => fallback,
          ),
        ),
        if (showKind)
          PositionedDirectional(
            end: -AppSpace.xs,
            bottom: -AppSpace.xs,
            child: Container(
              padding: const EdgeInsets.all(AppSpace.xs),
              decoration: BoxDecoration(
                color: c.surface,
                shape: BoxShape.circle,
                border: Border.all(color: c.hairline),
              ),
              child: CategoryIcon(category, size: AppIconSize.small),
            ),
          ),
      ],
    );
  }
}

/// A counterparty's name with their verified tick, rating and completed
/// delivery count when the server sent them.
class PersonTrustLine extends StatelessWidget {
  const PersonTrustLine({
    required this.name,
    this.rating,
    this.deliveries,
    this.verified,
    this.style,
    super.key,
  });

  final String name;
  final TravelerRating? rating;
  final int? deliveries;
  final bool? verified;
  final TextStyle? style;

  @override
  Widget build(BuildContext context) {
    final hasRating = rating?.hasScore ?? false;
    final hasDeliveries = (deliveries ?? 0) > 0;
    final isVerified = verified == true;
    if (!isVerified && !hasRating && !hasDeliveries) {
      return Text(name, style: style);
    }
    final l = L.of(context);
    final c = context.colors;
    return Wrap(
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: AppSpace.sm,
      runSpacing: 2,
      children: [
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Flexible(child: Text(name, style: style)),
            if (isVerified) ...[
              const SizedBox(width: AppSpace.xs),
              Semantics(
                label: l.findTravelersIdentityVerified,
                excludeSemantics: true,
                child: Icon(
                  Icons.verified_rounded,
                  size: AppIconSize.small,
                  color: c.success,
                ),
              ),
            ],
          ],
        ),
        if (hasRating)
          Semantics(
            label: l.publicRatingA11y(formatRating(context, rating!.average!)),
            excludeSemantics: true,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  Icons.star_rounded,
                  size: AppIconSize.small,
                  color: c.star,
                ),
                const SizedBox(width: 2),
                Text(formatRating(context, rating!.average!), style: style),
              ],
            ),
          ),
        if (hasDeliveries)
          Text(l.findTravelersDeliveries(deliveries!), style: style),
      ],
    );
  }
}

/// What kind of thing is inside.
class CategoryIcon extends StatelessWidget {
  const CategoryIcon(this.category, {this.size = AppIconSize.large, super.key});

  final ItemCategory category;
  final double size;

  @override
  Widget build(BuildContext context) => switch (category) {
    ItemCategory.documents => Icon(
      Icons.description_outlined,
      size: size,
      color: context.colors.textPrimary,
    ),
    ItemCategory.electronics => WasslaIcon(WasslaGlyph.electronics, size: size),
    ItemCategory.clothing => WasslaIcon(WasslaGlyph.clothes, size: size),
    ItemCategory.medicine => WasslaIcon(WasslaGlyph.medicine, size: size),
    ItemCategory.beautyCare => WasslaIcon(WasslaGlyph.beauty, size: size),
    ItemCategory.food => Icon(
      parcelCategoryIcon('restaurant'),
      size: size,
      color: context.colors.textPrimary,
    ),
    ItemCategory.smallBox => WasslaIcon(WasslaGlyph.parcel, size: size),
    ItemCategory.other ||
    ItemCategory.unknown => WasslaIcon(WasslaGlyph.other, size: size),
  };
}
