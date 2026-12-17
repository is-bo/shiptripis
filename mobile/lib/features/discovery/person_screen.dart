/// One person's public page.
///
/// What the server publishes about somebody who opted in: a first name, the
/// trust summary, the routes they chose to show, their recent published
/// reviews, and their live trips or open requests. There is no message button.
/// A viewer's only way to follow a person is a **route alert**, because chat
/// begins inside a match and nowhere else (spec 4.4).
///
/// It is deliberately distinct from the account hub in Profile: nothing here
/// is a setting, and nothing private (surname, email, phone, address, payout,
/// moderation) is ever in the payload or on the screen.
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/discovery_state.dart';
import '../../app/router.dart';
import '../../core/api/api_exception.dart';
import '../../core/api/error_codes.dart';
import '../../core/format/locale_formats.dart';
import '../../core/session/session.dart';
import '../../data/discovery_repository.dart';
import '../../design/components/feedback.dart';
import '../../design/components/navigation.dart';
import '../../design/components/primitives.dart';
import '../../design/components/route.dart';
import '../../design/layout/app_scaffold.dart';
import '../../design/tokens.dart';
import '../../domain/public_discovery.dart';
import '../../domain/reviews.dart';
import '../../l10n/app_localizations.dart';
import '../auth/account_gate.dart';
import '../common/listing_safety.dart';
import '../common/traveler_candidate_card.dart';
import '../reviews/review_widgets.dart';
import 'discovery_actions.dart';
import 'discovery_widgets.dart';

class PersonScreen extends ConsumerWidget {
  const PersonScreen({required this.profileId, super.key});

  final String profileId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = L.of(context);
    final lookup = ref.watch(personProvider(profileId)).ofCurrentAccount;
    final error = lookup.error;
    final gone =
        !lookup.hasValue &&
        error is ApiException &&
        error.code == ApiErrorCode.profileNotFound;
    final page = switch (lookup.value) {
      PersonFound(:final page) => page,
      _ => null,
    };

    return AppScaffold(
      topBar: AppTopBar(
        title: l.personTitle,
        showBack: true,
        actions: [
          // The menu needs the person's name for the block confirmation, and
          // there is nothing to report until the server has answered.
          if (page != null && !isOwnProfile(ref, profileId))
            ListingSafetyMenu(
              target: ListingTarget.profile(profileId),
              name: page.profile.person.displayName,
            ),
        ],
      ),
      body: gone
          ? AppEmptyState(
              title: l.personGoneTitle,
              body: l.discoveryProfileGone,
              icon: Icons.person_off_outlined,
            )
          : DiscoverySection<PersonLookup>(
              value: lookup,
              onRetry: () => ref.invalidate(personProvider(profileId)),
              skeleton: ListView(
                padding: AppScrollPadding.page(context),
                children: const [SkeletonDetail()],
              ),
              data: (data) => switch (data) {
                PersonDisabled() => AppEmptyState(
                  title: l.discoveryProfilesOffTitle,
                  body: l.discoveryProfilesOff,
                  icon: Icons.pause_circle_outline_rounded,
                ),
                PersonFound(:final page) => RefreshIndicator(
                  onRefresh: () async =>
                      ref.invalidate(personProvider(profileId)),
                  child: _PersonBody(profileId: profileId, page: page),
                ),
              },
            ),
    );
  }
}

class _PersonBody extends StatelessWidget {
  const _PersonBody({required this.profileId, required this.page});

  final String profileId;
  final PersonPage page;

  @override
  Widget build(BuildContext context) {
    final l = L.of(context);
    final profile = page.profile;
    final name = profile.person.displayName;

    return ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: AppScrollPadding.page(context),
      children: [
        AppCard(
          padding: EdgeInsets.zero,
          child: PublicProfileSummary(
            card: profile,
            onRatingTap: profile.person.hasRating
                ? () => context.openPersonReviews(profileId)
                : null,
          ),
        ),
        SectionHeader(
          title: l.personUsualRoutes,
          subtitle: profile.usualRoutes.isEmpty
              ? null
              : l.personAlertHint(name),
        ),
        if (profile.usualRoutes.isEmpty)
          Text(
            l.personNoUsualRoutes(name),
            style: Theme.of(context).textTheme.bodyMedium?.copyWith(
              color: context.colors.textSecondary,
            ),
          )
        else
          // Displayed as a route pair ("Paris ↔ Algiers"), never as a trip.
          for (final route in profile.usualRoutes)
            _RouteAlertRow(route: route, profileId: profileId),
        if (profile.person.hasRating) _RecentReviews(profileId: profileId),
        if (page.trips.isNotEmpty) ...[
          SectionHeader(title: l.personTrips(name)),
          for (final trip in page.trips) ...[
            TripListingCard(
              card: trip,
              onTap: () => showTripPreview(context, trip),
            ),
            const SizedBox(height: AppSpace.md),
          ],
        ],
        if (page.requests.isNotEmpty) ...[
          SectionHeader(title: l.personRequests(name)),
          for (final request in page.requests) ...[
            RequestListingCard(
              card: request,
              onTap: () => showRequestPreview(context, request),
            ),
            const SizedBox(height: AppSpace.md),
          ],
        ],
        if (page.trips.isEmpty && page.requests.isEmpty) ...[
          const SizedBox(height: AppSpace.lg),
          InfoNotice(
            message: l.personNothingListed(name),
            icon: Icons.inbox_outlined,
          ),
        ],
      ],
    );
  }
}

/// The trust summary every public profile surface shares: avatar, first name,
/// identity status, published rating with its review count, completed
/// deliveries and the month they joined.
class PublicProfileSummary extends StatelessWidget {
  const PublicProfileSummary({
    required this.card,
    this.onRatingTap,
    this.padding = const EdgeInsets.all(AppSpace.lg),
    super.key,
  });

  final ProfileCard card;

  /// When given, the rating opens the person's full review list.
  final VoidCallback? onRatingTap;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    final l = L.of(context);
    final c = context.colors;
    final text = Theme.of(context).textTheme;
    final locale = Localizations.localeOf(context);
    final person = card.person;
    final name = person.displayName;
    final since = card.memberSince;

    return Padding(
      padding: padding,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          AppAvatar(
            initials: travelerInitial(name),
            name: name,
            photo: person.photo,
            size: 56,
            isVerified: person.identityVerified,
          ),
          const SizedBox(width: AppSpace.lg),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  name,
                  style: text.titleLarge?.copyWith(fontWeight: FontWeight.w700),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
                const SizedBox(height: AppSpace.xs),
                Row(
                  children: [
                    Icon(
                      person.identityVerified
                          ? Icons.verified_rounded
                          : Icons.badge_outlined,
                      size: AppIconSize.small,
                      color: person.identityVerified
                          ? c.success
                          : c.textTertiary,
                    ),
                    const SizedBox(width: AppSpace.xs),
                    Flexible(
                      child: Text(
                        person.identityVerified
                            ? l.findTravelersIdentityVerified
                            : l.identityNotVerified,
                        style: text.labelMedium,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: AppSpace.sm),
                if (person.hasRating)
                  _RatingSummary(person: person, onTap: onRatingTap)
                else
                  RatingOrNew(person: person, l: l),
                const SizedBox(height: AppSpace.xs),
                Text(
                  l.findTravelersDeliveries(person.completedDeliveries),
                  style: text.bodySmall?.copyWith(color: c.textSecondary),
                ),
                if (since != null) ...[
                  const SizedBox(height: AppSpace.xs),
                  Text(
                    l.profileMemberSince(
                      LocaleFormats.monthYear(locale, since),
                    ),
                    style: text.bodySmall?.copyWith(color: c.textTertiary),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _RatingSummary extends StatelessWidget {
  const _RatingSummary({required this.person, this.onTap});

  final PublicPerson person;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final rating = person.rating;
    if (onTap != null) {
      return ReviewsLink(rating: rating, onTap: onTap!);
    }
    final l = L.of(context);
    final c = context.colors;
    final text = Theme.of(context).textTheme;
    final value = rating.average!.toStringAsFixed(1);
    return Semantics(
      label: l.reviewsRatingA11y(value, rating.count),
      excludeSemantics: true,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            Icons.star_rounded,
            size: AppIconSize.medium,
            color: c.attention,
          ),
          const SizedBox(width: AppSpace.xs),
          Flexible(
            child: Text(
              '$value · ${l.reviewsCount(rating.count)}',
              style: text.labelLarge?.copyWith(
                fontWeight: FontWeight.w700,
                color: c.brandInk,
              ),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ],
      ),
    );
  }
}

/// "Paris ↔ Algiers": a usual route pair, compact and not a trip. Screen
/// readers hear the same direction word every route uses.
class UsualRouteLabel extends StatelessWidget {
  const UsualRouteLabel({required this.route, this.style, super.key});

  final UsualRoute route;
  final TextStyle? style;

  @override
  Widget build(BuildContext context) {
    final l = L.of(context);
    final locale = Localizations.localeOf(context);
    final stops = placeStops([route.origin, route.destination]);
    return Semantics(
      label: routeSemanticLabel(stops: stops, locale: locale),
      excludeSemantics: true,
      child: Text(
        l.usualRoutePair(route.origin.label, route.destination.label),
        style:
            style ??
            Theme.of(
              context,
            ).textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700),
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
      ),
    );
  }
}

/// The most recent published reviews, with the way to the full list. Only a
/// rated profile shows it; the rows never name an author or a delivery.
class _RecentReviews extends ConsumerWidget {
  const _RecentReviews({required this.profileId});

  final String profileId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = L.of(context);
    final provider = reviewsFeedProvider(PersonReviews(profileId));
    final feedAsync = ref.watch(provider).ofCurrentAccount;
    if (feedAsync.value?.disabled == true) return const SizedBox.shrink();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SectionHeader(
          title: l.reviewsTitle,
          actionLabel: l.actionSeeAll,
          onAction: () => context.openPersonReviews(profileId),
        ),
        switch (feedAsync) {
          AsyncData(:final value) when value.items.isEmpty => InfoNotice(
            message: l.reviewsEmptyBody,
            icon: Icons.star_outline_rounded,
          ),
          AsyncData(:final value) => Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final review in value.items.take(2)) ...[
                _RecentReviewCard(review: review),
                const SizedBox(height: AppSpace.md),
              ],
            ],
          ),
          AsyncError(:final error) => _reviewFailure(
            context,
            error,
            () => ref.invalidate(provider),
          ),
          _ => const SkeletonCardList(count: 1),
        },
      ],
    );
  }

  Widget _reviewFailure(
    BuildContext context,
    Object? error,
    VoidCallback onRetry,
  ) {
    final copy = describeFailure(context, error);
    return InfoNotice(
      title: copy.title,
      message: copy.body,
      tone: copy.tone,
      icon: copy.icon,
      actionLabel: L.of(context).actionRetry,
      onAction: onRetry,
    );
  }
}

class _RecentReviewCard extends StatelessWidget {
  const _RecentReviewCard({required this.review});

  final PublicReview review;

  @override
  Widget build(BuildContext context) {
    final l = L.of(context);
    final c = context.colors;
    final text = Theme.of(context).textTheme;
    final locale = Localizations.localeOf(context);
    final month = review.month;
    final written = [
      review.writtenBySender ? l.reviewsFromSender : l.reviewsFromTraveler,
      if (month != null) LocaleFormats.monthYear(locale, month),
    ].join(' · ');

    return AppCard(
      padding: const EdgeInsets.all(AppSpace.md),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              ReviewStars(score: review.score),
              const SizedBox(width: AppSpace.md),
              Expanded(
                child: Text(
                  written,
                  style: text.bodySmall?.copyWith(color: c.textTertiary),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
          if (review.tags.isNotEmpty) ...[
            const SizedBox(height: AppSpace.sm),
            ReviewTags(tags: review.tags),
          ],
          if (review.commentRemoved) ...[
            const SizedBox(height: AppSpace.sm),
            Row(
              children: [
                Icon(
                  Icons.visibility_off_outlined,
                  size: AppIconSize.small,
                  color: c.textTertiary,
                ),
                const SizedBox(width: AppSpace.xs),
                Expanded(
                  child: Text(
                    l.reviewsCommentRemoved,
                    style: text.bodySmall?.copyWith(
                      color: c.textTertiary,
                      fontStyle: FontStyle.italic,
                    ),
                  ),
                ),
              ],
            ),
          ] else if (review.hasComment) ...[
            const SizedBox(height: AppSpace.sm),
            Text(
              review.comment!,
              style: text.bodyMedium?.copyWith(color: c.textSecondary),
            ),
          ],
        ],
      ),
    );
  }
}

/// A usual route with its alert switch. The switch reads the member's own
/// alerts, so it is on exactly when the server holds that alert.
class _RouteAlertRow extends ConsumerStatefulWidget {
  const _RouteAlertRow({required this.route, required this.profileId});

  final UsualRoute route;
  final String profileId;

  @override
  ConsumerState<_RouteAlertRow> createState() => _RouteAlertRowState();
}

class _RouteAlertRowState extends ConsumerState<_RouteAlertRow> {
  static const watches = AlertWatch.trips;

  bool _busy = false;

  RouteAlert? _existing(List<RouteAlert> alerts) {
    final route = widget.route;
    return alerts
        .where(
          (a) =>
              a.subjectProfileId == widget.profileId &&
              a.watches == watches &&
              a.origin.placeId == route.origin.placeId &&
              a.destination.placeId == route.destination.placeId,
        )
        .firstOrNull;
  }

  Future<void> _toggle(bool on, RouteAlert? existing) async {
    final l = L.of(context);
    final wasGuest = ref.read(isGuestProvider);
    // The side the person asked from. Signing in can move the page to the
    // account's own side; the alert they asked for is still this one, and the
    // server decides whether the account may hold it.
    if (!await ensureAccount(context, AccountReason.alert) || !mounted) return;
    setState(() => _busy = true);
    try {
      final repo = ref.read(discoveryRepositoryProvider);
      var current = existing;
      if (wasGuest) {
        // Signed in just now: the member may already watch this route.
        current = _existing(await ref.read(routeAlertsProvider.future));
      }
      if (on && current == null) {
        await repo.createAlert(
          watches: watches,
          originPlaceId: widget.route.origin.placeId,
          destinationPlaceId: widget.route.destination.placeId,
          subjectProfileId: widget.profileId,
        );
      } else if (!on && current != null) {
        await repo.deleteAlert(current.id);
      }
      ref.invalidate(routeAlertsProvider);
      await ref.read(routeAlertsProvider.future);
      if (!mounted) return;
      AppSnack.success(context, on ? l.alertTurnedOn : l.alertTurnedOff);
    } on Object catch (error) {
      if (!mounted) return;
      AppSnack.failure(
        context,
        error,
        fallback: discoveryFailureMessage(context, error),
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = L.of(context);
    final c = context.colors;
    final text = Theme.of(context).textTheme;
    final alerts = ref.watch(routeAlertsProvider).ofCurrentAccount;
    final existing = alerts.hasValue ? _existing(alerts.requireValue) : null;
    final stops = placeStops([widget.route.origin, widget.route.destination]);

    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpace.sm),
      child: AppCard(
        padding: const EdgeInsetsDirectional.only(
          start: AppSpace.md,
          end: AppSpace.xs,
        ),
        child: Row(
          children: [
            Expanded(
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: AppSpace.md),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    UsualRouteLabel(
                      route: widget.route,
                      style: text.titleSmall,
                    ),
                    const SizedBox(height: AppSpace.xs),
                    Text(
                      l.alertSwitchLabel,
                      style: text.bodySmall?.copyWith(color: c.textSecondary),
                    ),
                  ],
                ),
              ),
            ),
            if (alerts.hasError && !alerts.hasValue)
              TextButton(
                onPressed: () => ref.invalidate(routeAlertsProvider),
                child: Text(l.actionRetry),
              )
            else
              MergeSemantics(
                child: Semantics(
                  label:
                      '${l.alertSwitchLabel}: '
                      '${routeSemanticLabel(stops: stops, locale: Localizations.localeOf(context))}',
                  toggled: existing != null,
                  child: Switch.adaptive(
                    value: existing != null,
                    onChanged: _busy || !alerts.hasValue
                        ? null
                        : (on) => _toggle(on, existing),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
