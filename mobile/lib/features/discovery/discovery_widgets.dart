/// The pieces public discovery is built from.
///
/// Cards render **only what the server sent** (spec 4.2): a first name, a
/// verified flag, a rating that may honestly be absent, cities rather than
/// addresses, and dates. There is no field here for a surname, a phone, a
/// street, a distance or a recipient, because the server never sends one and
/// the client has nothing to fall back on.
///
/// Every card is the same shape on Home, in Browse and on a person's page, so a
/// listing recognised in one place is recognised in the next.
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/discovery_state.dart' show AccountScopedValue, DiscoveryFeed;
import '../../core/format/locale_formats.dart';
import '../../core/money/local_prices.dart';
import '../../core/session/session.dart' show isGuestProvider;
import '../../data/repositories.dart' show parcelCategoriesProvider;
import '../../design/components/feedback.dart';
import '../../design/components/money.dart';
import '../../design/components/place.dart';
import '../../design/components/primitives.dart';
import '../../design/components/route.dart';
import '../../design/components/status.dart';
import '../../design/layout/app_scaffold.dart';
import '../../design/tokens.dart';
import '../../design/typography.dart';
import '../../domain/parcel_catalogue.dart';
import '../../domain/public_discovery.dart';
import '../common/formatters.dart';
import '../../l10n/app_localizations.dart';
import '../common/delivery_card.dart' show ParcelThumb;
import '../common/traveler_candidate_card.dart';
import '../requests/request_labels.dart';

// ---------------------------------------------------------------------------
// Places and copy
// ---------------------------------------------------------------------------

/// The route of a card as inline stops. A leg with no label is dropped rather
/// than printed as a blank.
List<InlineRouteStop> placeStops(Iterable<PlaceRef?> places) => [
  for (final place in places)
    if (place != null && place.label.isNotEmpty)
      InlineRouteStop(label: place.label),
];

/// "14 kg left" on a card; empty when the server sent no figure.
String spaceLeftLabel(L l, int? kg) => switch (kg) {
  null => '',
  < 1 => l.tripSpaceLeftUnderOne,
  _ => l.tripSpaceLeft('$kg'),
};

/// Localized root category names of a public request, in the order the server
/// sent them. A catalogue root's own label wins; the legacy keys keep their
/// built-in wording until the catalogue arrives. A key neither names is
/// skipped rather than shown raw or called "Something else".
String requestCategoryLabel({
  required L l,
  required Locale locale,
  required Iterable<String> keys,
  required List<ParcelCategory>? roots,
}) {
  final byKey = {
    for (final root in roots ?? const <ParcelCategory>[]) root.key: root,
  };
  final labels = <String>[];
  for (final key in keys) {
    final fromCatalogue =
        byKey[key]?.labels.localizedLabel(locale).trim() ?? '';
    final label = fromCatalogue.isNotEmpty
        ? fromCatalogue
        : _legacyRequestCategoryLabel(l, key);
    if (label != null && label.isNotEmpty && !labels.contains(label)) {
      labels.add(label);
    }
  }
  return labels.join(' · ');
}

String? _legacyRequestCategoryLabel(L l, String key) => switch (key) {
  'documents' => l.requestCategoryDocuments,
  'small_box' => l.requestCategorySmallBox,
  'electronics' => l.requestCategoryElectronics,
  'clothing' => l.requestCategoryClothing,
  'other' => l.requestCategoryOther,
  _ => null,
};

/// "Samira, Paris to Algiers" — what a screen reader says for a card.
String _spoken(Iterable<String> parts) =>
    parts.where((part) => part.trim().isNotEmpty).join(' · ');

// ---------------------------------------------------------------------------
// A person on a card
// ---------------------------------------------------------------------------

/// Avatar, first name and the trust summary. An unrated person is "New", never
/// a number.
class PublicPersonRow extends StatelessWidget {
  const PublicPersonRow({
    required this.person,
    this.avatarSize = 34,
    this.nameStyle,
    super.key,
  });

  final PublicPerson person;
  final double avatarSize;
  final TextStyle? nameStyle;

  @override
  Widget build(BuildContext context) {
    final l = L.of(context);
    final c = context.colors;
    final text = Theme.of(context).textTheme;
    final name = person.displayName.trim();

    return Row(
      children: [
        AppAvatar(
          initials: travelerInitial(name),
          name: name,
          photo: person.photo,
          size: avatarSize,
          isVerified: person.identityVerified,
        ),
        const SizedBox(width: AppSpace.sm),
        Expanded(
          child: Text(
            name,
            style:
                nameStyle ??
                text.titleSmall?.copyWith(
                  fontWeight: FontWeight.w700,
                  color: c.textPrimary,
                ),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ),
        const SizedBox(width: AppSpace.xs),
        RatingOrNew(person: person, l: l),
      ],
    );
  }
}

/// A star and a number, or the "New" pill. Never both and never a made-up
/// number.
class RatingOrNew extends StatelessWidget {
  const RatingOrNew({required this.person, required this.l, super.key});

  final PublicPerson person;
  final L l;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final text = Theme.of(context).textTheme;
    final rating = person.rating;

    if (rating.hasScore) {
      final value = formatRating(context, rating.average!);
      return Semantics(
        label: l.publicRatingA11y(value),
        excludeSemantics: true,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.star_rounded,
              size: AppIconSize.small,
              color: c.attention,
            ),
            const SizedBox(width: AppSpace.xs),
            Text(
              value,
              style: text.labelMedium?.copyWith(
                fontWeight: FontWeight.w700,
                color: c.textPrimary,
              ),
            ),
          ],
        ),
      );
    }

    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpace.sm,
        vertical: AppSpace.xs,
      ),
      decoration: BoxDecoration(
        color: c.brandSoft,
        borderRadius: AppRadius.rPill,
      ),
      child: Text(
        l.findTravelersNewTraveller,
        style: text.labelSmall?.copyWith(
          color: c.brandStrong,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Cards
// ---------------------------------------------------------------------------

/// A published trip, as a sender browses it.
class TripListingCard extends StatelessWidget {
  const TripListingCard({required this.card, required this.onTap, super.key});

  final TripCard card;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final l = L.of(context);
    final c = context.colors;
    final text = Theme.of(context).textTheme;
    final locale = Localizations.localeOf(context);

    final stops = placeStops(card.stops);
    final when = card.nextDepartureAt ?? card.departsAt;
    // A departure reads on the clock of the trip's first stop.
    final departureZone = card.stops.isEmpty ? null : card.stops.first.timeZone;
    final capacity = spaceLeftLabel(l, card.freeWeightKg);
    final modes = card.modes;

    return AppCard(
      onTap: onTap,
      padding: const EdgeInsets.all(AppSpace.md),
      semanticLabel: _spoken([
        card.traveler.displayName,
        routeSemanticLabel(stops: stops, locale: locale),
        if (when != null)
          l.tripLeaves(
            LocaleFormats.dayMonth(locale, when, zone: departureZone),
          ),
        capacity,
      ]),
      child: Row(
        children: [
          AppAvatar(
            initials: travelerInitial(card.traveler.displayName),
            name: card.traveler.displayName,
            photo: card.traveler.photo,
            size: 56,
            isVerified: card.traveler.identityVerified,
          ),
          const SizedBox(width: AppSpace.md),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        card.traveler.displayName.trim(),
                        style: text.titleMedium,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    const SizedBox(width: AppSpace.sm),
                    RatingOrNew(person: card.traveler, l: l),
                  ],
                ),
                InlineRoute(stops: stops, style: text.bodyMedium),
                const SizedBox(height: AppSpace.xs),
                Row(
                  children: [
                    for (final mode in modes) ...[
                      Icon(
                        mode.icon,
                        size: AppIconSize.small,
                        color: c.textSecondary,
                      ),
                      const SizedBox(width: AppSpace.xs),
                    ],
                    Expanded(
                      child: Text(
                        [
                          if (when != null)
                            LocaleFormats.dayMonth(
                              locale,
                              when,
                              zone: departureZone,
                            ),
                          if (capacity.isNotEmpty) capacity,
                        ].join(' · '),
                        style: text.bodyMedium?.copyWith(
                          color: c.textSecondary,
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(width: AppSpace.xs),
          Icon(Icons.chevron_right_rounded, color: c.textTertiary),
        ],
      ),
    );
  }
}

/// An open request, as a traveler browses it.
class RequestListingCard extends ConsumerWidget {
  const RequestListingCard({
    required this.card,
    required this.onTap,
    super.key,
  });

  final RequestCard card;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = L.of(context);
    final c = context.colors;
    final text = Theme.of(context).textTheme;
    final locale = Localizations.localeOf(context);
    final categoryRoots = ref.watch(parcelCategoriesProvider(null)).value;
    final categoryLabel = requestCategoryLabel(
      l: l,
      locale: locale,
      keys: card.categoryKeys,
      roots: categoryRoots,
    );

    final stops = placeStops([card.pickup, card.delivery]);
    final deadline = card.deadlineAt;
    final reward = card.totalOfferedReward;
    final weight = requestWeightLabel(context, card.weightKg, card.category);
    final pickupStart = card.readyWindowStart;
    final pickupEnd = card.readyWindowEnd;
    final pickupOnly = pickupStart ?? pickupEnd;
    final pickup = pickupStart != null && pickupEnd != null
        ? LocaleFormats.range(
            locale,
            pickupStart,
            pickupEnd,
            zone: card.pickup?.timeZone,
          )
        : pickupOnly == null
        ? null
        : LocaleFormats.dateTime(
            locale,
            pickupOnly,
            zone: card.pickup?.timeZone,
          );

    final beside = hasRoomBeside(context);
    final money = reward == null
        ? null
        : MoneyText(
            reward,
            side: MoneySide.earns,
            showEuros: true,
            alignment: beside
                ? CrossAxisAlignment.end
                : CrossAxisAlignment.start,
            color: c.success,
            size: AppTypography.section,
            weight: 700,
            semanticPrefix: l.requestOfferedReward,
          );
    final spokenReward = reward == null
        ? null
        : switch (reward.localOf(context, MoneySide.earns)) {
            final local? => l.a11yMoneyEstimate(
              local.format(locale),
              reward.format(locale),
            ),
            null => reward.format(locale),
          };

    return AppCard(
      onTap: onTap,
      padding: const EdgeInsets.all(AppSpace.md),
      semanticLabel: _spoken([
        card.title,
        routeSemanticLabel(stops: stops, locale: locale),
        if (categoryLabel.isNotEmpty) categoryLabel,
        weight,
        if (pickup != null) '${l.requestReadyWindow}: $pickup',
        if (deadline != null)
          l.requestCardDeadline(
            LocaleFormats.dayMonth(
              locale,
              deadline,
              zone: card.delivery?.timeZone,
            ),
          ),
        ?spokenReward,
      ]),
      child: Row(
        children: [
          ParcelThumb(
            category: card.category,
            requestId: card.requestId,
            mediaId: ref.watch(isGuestProvider) ? null : card.itemPhotoMediaId,
            size: 72,
          ),
          const SizedBox(width: AppSpace.md),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: Text(
                        card.title,
                        style: text.titleSmall,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    if (money != null && beside) ...[
                      const SizedBox(width: AppSpace.sm),
                      money,
                    ],
                  ],
                ),
                if (money != null && !beside) money,
                const SizedBox(height: AppSpace.xs),
                InlineRoute(stops: stops, style: text.bodyMedium),
                Text(
                  [
                    if (weight.isNotEmpty) weight else categoryLabel,
                    if (deadline != null)
                      l.browseByDay(
                        LocaleFormats.dayMonth(
                          locale,
                          deadline,
                          zone: card.delivery?.timeZone,
                        ),
                      ),
                  ].where((part) => part.isNotEmpty).join(' · '),
                  style: text.bodyMedium?.copyWith(color: c.textSecondary),
                ),
                if (card.fragile) ...[
                  const SizedBox(height: AppSpace.xs),
                  Row(
                    children: [
                      Icon(
                        Icons.wine_bar_outlined,
                        size: AppIconSize.small,
                        color: c.attention,
                      ),
                      const SizedBox(width: AppSpace.sm),
                      Text(
                        l.requestFragile,
                        style: text.labelLarge?.copyWith(color: c.attention),
                      ),
                    ],
                  ),
                ],
              ],
            ),
          ),
          Icon(Icons.chevron_right_rounded, color: c.textTertiary),
        ],
      ),
    );
  }
}

/// A person, on Home's offer of a public profile and in the People list.
class ProfileTile extends StatelessWidget {
  const ProfileTile({
    required this.card,
    required this.onTap,
    this.width = 232,
    super.key,
  });

  final ProfileCard card;
  final VoidCallback? onTap;
  final double? width;

  @override
  Widget build(BuildContext context) {
    final l = L.of(context);
    final c = context.colors;
    final text = Theme.of(context).textTheme;
    final locale = Localizations.localeOf(context);
    final since = card.memberSince;
    final route = card.usualRoutes.isEmpty ? null : card.usualRoutes.first;

    final tile = AppCard(
      onTap: onTap,
      padding: const EdgeInsets.all(AppSpace.md),
      semanticLabel: _spoken([
        card.person.displayName,
        if (since != null)
          l.profileMemberSince(LocaleFormats.monthYear(locale, since)),
      ]),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          PublicPersonRow(person: card.person, avatarSize: 40),
          const SizedBox(height: AppSpace.sm),
          if (card.person.completedDeliveries > 0)
            Text(
              l.findTravelersDeliveries(card.person.completedDeliveries),
              style: text.bodySmall?.copyWith(color: c.textSecondary),
            ),
          if (since != null)
            Text(
              l.profileMemberSince(LocaleFormats.monthYear(locale, since)),
              style: text.bodySmall?.copyWith(color: c.textTertiary),
            ),
          const SizedBox(height: AppSpace.sm),
          if (route != null)
            InlineRoute(
              stops: placeStops([route.origin, route.destination]),
              style: text.labelMedium?.copyWith(color: c.textPrimary),
            )
          else
            Text(
              l.profileNoUsualRoutes,
              style: text.bodySmall?.copyWith(color: c.textTertiary),
            ),
        ],
      ),
    );

    return width == null ? tile : SizedBox(width: width, child: tile);
  }
}

// ---------------------------------------------------------------------------
// Sections
// ---------------------------------------------------------------------------

/// A horizontal run that spans the full screen width, its content inset by the
/// page gutter at both ends: the first card lines up with the page and the last
/// one scrolls clear of the edge instead of being cut at the gutter line.
///
/// The parent must have no horizontal padding of its own.
class _EdgeToEdgeRow extends StatelessWidget {
  const _EdgeToEdgeRow({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => SingleChildScrollView(
    scrollDirection: Axis.horizontal,
    padding: const EdgeInsetsDirectional.symmetric(horizontal: AppSpace.gutter),
    child: child,
  );
}

/// The frame every discovery read shares.
///
/// Loads on its own: a failure here is an [InlineFailure] with a retry, and
/// the rest of the page stays usable. When a refresh fails but earlier content
/// exists, the content stays and says so — a calm "showing what we loaded
/// earlier" instead of a screen that suddenly goes blank.
class DiscoverySection<T> extends StatelessWidget {
  const DiscoverySection({
    required this.value,
    required this.data,
    required this.onRetry,
    this.skeleton,
    super.key,
  });

  final AsyncValue<T> value;
  final Widget Function(T data) data;
  final VoidCallback onRetry;
  final Widget? skeleton;

  @override
  Widget build(BuildContext context) {
    final current = value.ofCurrentAccount;
    if (current.hasValue) {
      final content = data(current.requireValue);
      if (!current.hasError) return content;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          StaleNote(onRetry: onRetry),
          Expanded(child: content),
        ],
      );
    }
    if (current.hasError) {
      return Padding(
        padding: const EdgeInsets.only(top: AppSpace.lg),
        child: InlineFailure(error: current.error, onRetry: onRetry),
      );
    }
    return skeleton ?? const SkeletonCardList(count: 2);
  }
}

/// "Showing what we loaded earlier", with a retry.
class StaleNote extends StatelessWidget {
  const StaleNote({required this.onRetry, super.key});

  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final l = L.of(context);
    final c = context.colors;
    final text = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.only(top: AppSpace.md),
      child: Semantics(
        liveRegion: true,
        child: Row(
          children: [
            Icon(
              Icons.history_rounded,
              size: AppIconSize.small,
              color: c.textTertiary,
            ),
            const SizedBox(width: AppSpace.sm),
            Expanded(
              child: Text(
                l.discoveryShowingEarlier,
                style: text.labelMedium?.copyWith(color: c.textSecondary),
              ),
            ),
            TextButton(onPressed: onRetry, child: Text(l.actionRetry)),
          ],
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Corridor chips
// ---------------------------------------------------------------------------

/// "All routes" and one chip per launch corridor.
class CorridorChips extends StatelessWidget {
  const CorridorChips({
    required this.selected,
    required this.onSelected,
    super.key,
  });

  final Corridor? selected;
  final ValueChanged<Corridor?> onSelected;

  @override
  Widget build(BuildContext context) {
    final l = L.of(context);
    return _EdgeToEdgeRow(
      child: Row(
        children: [
          _CorridorChip(
            selected: selected == null,
            semanticLabel: l.corridorAll,
            onTap: () => onSelected(null),
            builder: (context, _, _) => Text(l.corridorAll),
          ),
          for (final corridor in Corridor.launchCorridors) ...[
            const SizedBox(width: AppSpace.sm),
            _CorridorChip(
              selected: selected == corridor,
              semanticLabel: l.corridorA11y(
                countryDisplayName(l, corridor.originCountry),
                countryDisplayName(l, corridor.destinationCountry),
              ),
              onTap: () => onSelected(corridor),
              // Painted in the chip's own foreground, so the selected chip's
              // route is white on navy rather than dark on navy.
              builder: (context, foreground, arrow) => InlineRoute(
                wrap: false,
                stops: [
                  InlineRouteStop(
                    label: countryDisplayName(l, corridor.originCountry),
                  ),
                  InlineRouteStop(
                    label: countryDisplayName(l, corridor.destinationCountry),
                  ),
                ],
                style: Theme.of(
                  context,
                ).textTheme.labelLarge?.copyWith(color: foreground),
                arrowColor: arrow,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _CorridorChip extends StatelessWidget {
  const _CorridorChip({
    required this.selected,
    required this.semanticLabel,
    required this.onTap,
    required this.builder,
  });

  final bool selected;
  final String semanticLabel;
  final VoidCallback onTap;

  /// Builds the chip's content from the chip's own text and arrow colours.
  final Widget Function(BuildContext context, Color foreground, Color arrow)
  builder;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final text = Theme.of(context).textTheme;
    final foreground = selected ? c.onBrand : c.textPrimary;
    final arrow = selected ? c.onBrand : c.textTertiary;

    return Semantics(
      button: true,
      selected: selected,
      label: semanticLabel,
      excludeSemantics: true,
      onTap: onTap,
      child: Material(
        color: selected ? c.brand : c.surface,
        borderRadius: AppRadius.rPill,
        child: InkWell(
          onTap: onTap,
          borderRadius: AppRadius.rPill,
          child: Container(
            constraints: const BoxConstraints(minHeight: AppSpace.minTapTarget),
            padding: const EdgeInsets.symmetric(horizontal: AppSpace.lg),
            alignment: Alignment.center,
            decoration: BoxDecoration(
              borderRadius: AppRadius.rPill,
              border: Border.all(color: selected ? c.brandInk : c.hairline),
            ),
            child: DefaultTextStyle.merge(
              style: text.labelLarge?.copyWith(
                color: foreground,
                fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
              ),
              child: builder(context, foreground, arrow),
            ),
          ),
        ),
      ),
    );
  }
}

/// Root category filter chips for Browse requests, read from the same public
/// catalogue as the sender form. Hidden while the catalogue has no choices.
class RequestCategoryChips extends ConsumerWidget {
  const RequestCategoryChips({
    required this.selected,
    required this.onSelected,
    super.key,
  });

  /// The chosen root key, or null for all categories.
  final String? selected;
  final ValueChanged<String?> onSelected;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = L.of(context);
    final locale = Localizations.localeOf(context);
    final roots =
        ref.watch(parcelCategoriesProvider(null)).value ??
        const <ParcelCategory>[];
    if (roots.isEmpty && selected == null) return const SizedBox.shrink();
    final choices = [
      for (final root in roots)
        (key: root.key, label: root.labels.localizedLabel(locale).trim()),
    ].where((choice) => choice.label.isNotEmpty).toList(growable: false);

    return _EdgeToEdgeRow(
      child: Row(
        children: [
          _CorridorChip(
            selected: selected == null,
            semanticLabel: l.tripStopAll,
            onTap: () => onSelected(null),
            builder: (context, _, _) => Text(l.tripStopAll),
          ),
          for (final choice in choices) ...[
            const SizedBox(width: AppSpace.sm),
            _CorridorChip(
              selected: selected == choice.key,
              semanticLabel: choice.label,
              onTap: () => onSelected(choice.key),
              builder: (context, _, _) => Text(choice.label),
            ),
          ],
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Paging footer
// ---------------------------------------------------------------------------

/// The end of a paged list: a spinner while the next page loads, a retry when it
/// failed, and nothing when the server said there is no more.
class FeedFooter extends StatelessWidget {
  const FeedFooter({
    required this.loadingMore,
    required this.error,
    required this.onRetry,
    super.key,
  });

  final bool loadingMore;
  final Object? error;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final l = L.of(context);
    if (loadingMore) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: AppSpace.lg),
        child: Center(
          child: Semantics(
            label: l.a11yLoadingContent,
            child: const SizedBox(
              width: 24,
              height: 24,
              child: CircularProgressIndicator(strokeWidth: 2.5),
            ),
          ),
        ),
      );
    }
    if (error != null) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: AppSpace.md),
        child: Center(
          child: AppButton(
            label: l.actionRetry,
            variant: AppButtonVariant.secondary,
            expand: false,
            onPressed: onRetry,
          ),
        ),
      );
    }
    return const SizedBox(height: AppSpace.lg);
  }
}

/// A lazy list that asks for the next page when the end comes into reach.
///
/// [header] scrolls with the rows, so a summary above a list is not a second
/// scroll view. [tail] scrolls under the last row, for a suggestion that must not stand
/// before what the person came for.
class PagedFeedList<T> extends StatelessWidget {
  const PagedFeedList({
    required this.feed,
    required this.itemBuilder,
    required this.onLoadMore,
    this.header,
    this.tail,
    super.key,
  });

  final DiscoveryFeed<T> feed;
  final Widget Function(BuildContext, T) itemBuilder;
  final Future<void> Function() onLoadMore;
  final Widget? header;
  final Widget? tail;

  @override
  Widget build(BuildContext context) {
    final lead = header == null ? 0 : 1;
    return NotificationListener<ScrollNotification>(
      onNotification: (notification) {
        if (feed.hasMore &&
            !feed.loadingMore &&
            feed.loadMoreError == null &&
            notification.metrics.pixels >=
                notification.metrics.maxScrollExtent - 240) {
          unawaited(onLoadMore());
        }
        return false;
      },
      child: ListView.builder(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: AppScrollPadding.page(context, top: AppSpace.sm),
        itemCount: lead + feed.items.length + 1,
        itemBuilder: (context, index) {
          if (lead == 1 && index == 0) return header;
          final row = index - lead;
          if (row == feed.items.length) {
            final footer = FeedFooter(
              loadingMore: feed.loadingMore,
              error: feed.loadMoreError,
              onRetry: () => unawaited(onLoadMore()),
            );
            return tail == null ? footer : Column(children: [footer, tail!]);
          }
          return Padding(
            padding: const EdgeInsets.only(bottom: AppSpace.md),
            child: itemBuilder(context, feed.items[row]),
          );
        },
      ),
    );
  }
}
