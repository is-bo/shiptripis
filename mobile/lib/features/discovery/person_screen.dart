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

import '../../core/format/sentences.dart';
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
import '../../design/components/trip.dart';
import '../../design/layout/app_scaffold.dart';
import '../../design/tokens.dart';
import '../../domain/public_discovery.dart';
import '../../domain/reviews.dart';
import '../../domain/transport_mode.dart';
import '../../l10n/app_localizations.dart';
import '../auth/account_gate.dart';
import '../common/listing_safety.dart';
import '../common/person_face.dart';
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
        showTitle: false,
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
      // The trip itself is where a parcel is asked for; the button opens it.
      footer: page == null || page.trips.isEmpty
          ? null
          : AppButton(
              label: l.personAsk(page.profile.person.displayName),
              onPressed: () => showTripPreview(context, page.trips.first),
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
      padding: page.trips.isEmpty
          ? AppScrollPadding.page(context)
          : AppScrollPadding.pageWithFooter(context),
      children: [
        PublicProfileFace(card: profile),
        const SizedBox(height: AppSpace.lg),
        for (final trip in page.trips) ...[
          _PersonTrip(card: trip, onTap: () => showTripPreview(context, trip)),
          const SizedBox(height: AppSpace.md),
        ],
        if (page.trips.isEmpty && page.requests.isEmpty) ...[
          HintLine(text: l.personNothingListed(name)),
          const SizedBox(height: AppSpace.md),
        ],
        if (profile.person.hasRating)
          _RecentReviews(
            profileId: profileId,
            count: profile.person.rating.count,
          ),
        if (page.requests.isNotEmpty) ...[
          SectionHeader(title: personSentence(l.personRequests(name))),
          for (final request in page.requests) ...[
            RequestListingCard(
              card: request,
              onTap: () => showRequestPreview(context, request),
            ),
            const SizedBox(height: AppSpace.md),
          ],
        ],
        if (profile.usualRoutes.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: AppSpace.md),
            child: Text(
              l.personNoUsualRoutes(name),
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                color: context.colors.textSecondary,
              ),
            ),
          )
        else ...[
          SectionHeader(
            title: l.personUsualRoutes,
            subtitle: l.personAlertHint(name),
          ),
          AppRowCard(
            children: [
              for (final route in profile.usualRoutes)
                _RouteAlertRow(route: route, profileId: profileId),
            ],
          ),
        ],
      ],
    );
  }
}

/// The face every public profile shares: first name, identity, published
/// score, completed deliveries and the month they joined.
class PublicProfileFace extends StatelessWidget {
  const PublicProfileFace({required this.card, super.key});

  final ProfileCard card;

  @override
  Widget build(BuildContext context) {
    final l = L.of(context);
    final person = card.person;
    final since = card.memberSince;
    return PersonFace(
      avatar: AppAvatar(
        initials: travelerInitial(person.displayName),
        name: person.displayName,
        photo: person.photo,
        size: PersonFace.avatarSize,
        isVerified: person.identityVerified,
      ),
      name: person.displayName,
      rating: person.rating,
      unrated: l.findTravelersNewTraveller,
      deliveries: person.completedDeliveries,
      notes: [
        person.identityVerified
            ? l.findTravelersIdentityVerified
            : l.identityNotVerified,
        if (since != null)
          l.profileMemberSince(
            LocaleFormats.monthYear(Localizations.localeOf(context), since),
          ),
      ],
    );
  }
}

/// One live trip: from, to, the hours, when it leaves and the room left.
class _PersonTrip extends StatelessWidget {
  const _PersonTrip({required this.card, required this.onTap});

  final TripCard card;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final l = L.of(context);
    final c = context.colors;
    final text = Theme.of(context).textTheme;
    final locale = Localizations.localeOf(context);
    final from = card.stops.firstOrNull;
    final to = card.stops.lastOrNull;
    // The next leg still ahead, on the clock of the first stop.
    final leaves = card.nextDepartureAt ?? card.departsAt;
    final space = spaceLeftLabel(l, card.freeWeightKg);
    final stops = placeStops(card.stops);
    String? hour(DateTime? at, PlaceRef? place) => at == null
        ? null
        : LocaleFormats.time(locale, at, zone: place?.timeZone);

    return AppCard(
      onTap: onTap,
      semanticLabel: [
        routeSemanticLabel(stops: stops, locale: locale),
        if (leaves != null)
          l.tripLeaves(
            LocaleFormats.dateTime(locale, leaves, zone: from?.timeZone),
          ),
        if (space.isNotEmpty) space,
      ].join(', '),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TripTimes(
            from: TripEnd(
              place: from?.label ?? '',
              countryCode: from?.countryCode,
              time: hour(card.departsAt, from),
            ),
            to: TripEnd(
              place: to?.label ?? '',
              countryCode: to?.countryCode,
              time: hour(card.arrivesAt, to),
            ),
            mode: card.modes.firstOrNull ?? TransportMode.flight,
          ),
          if (stops.length > 2) ...[
            const SizedBox(height: AppSpace.sm),
            InlineRoute(
              stops: stops,
              style: text.bodyMedium?.copyWith(color: c.textSecondary),
            ),
          ],
          const SizedBox(height: AppSpace.md),
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            spacing: AppSpace.md,
            children: [
              if (leaves != null)
                Text(
                  l.tripLeaves(
                    LocaleFormats.dayMonth(
                      locale,
                      leaves,
                      zone: from?.timeZone,
                    ),
                  ),
                  style: text.bodyMedium?.copyWith(color: c.textSecondary),
                ),
              if (space.isNotEmpty)
                Text(space, style: text.titleSmall?.copyWith(color: c.success)),
            ],
          ),
        ],
      ),
    );
  }
}

/// The latest published review, with the way to the full list. Only a
/// rated profile shows it; the rows never name an author or a delivery.
class _RecentReviews extends ConsumerWidget {
  const _RecentReviews({required this.profileId, required this.count});

  final String profileId;
  final int count;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = L.of(context);
    final provider = reviewsFeedProvider(PersonReviews(profileId));
    final feedAsync = ref.watch(provider).ofCurrentAccount;
    if (feedAsync.value?.disabled == true) return const SizedBox.shrink();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        switch (feedAsync) {
          AsyncData(:final value) when value.items.isEmpty => InfoNotice(
            message: l.reviewsEmptyBody,
            icon: Icons.star_outline_rounded,
          ),
          AsyncData(:final value) => _RecentReviewCard(
            review: value.items.first,
          ),
          AsyncError(:final error) => _reviewFailure(
            context,
            error,
            () => ref.invalidate(provider),
          ),
          _ => const SkeletonCardList(count: 1),
        },
        AppButton(
          label: l.personSeeAllReviews(count),
          variant: AppButtonVariant.tertiary,
          onPressed: () => context.openPersonReviews(profileId),
        ),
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
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ReviewStars(score: review.score),
          if (review.commentRemoved) ...[
            const SizedBox(height: AppSpace.sm),
            HintLine(
              text: l.reviewsCommentRemoved,
              icon: Icons.visibility_off_outlined,
            ),
          ] else if (review.hasComment) ...[
            const SizedBox(height: AppSpace.sm),
            Text(review.comment!, style: text.bodyLarge),
          ],
          if (review.tags.isNotEmpty) ...[
            const SizedBox(height: AppSpace.sm),
            ReviewTags(tags: review.tags),
          ],
          const SizedBox(height: AppSpace.sm),
          Text(
            written,
            style: text.bodyMedium?.copyWith(color: c.textSecondary),
          ),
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

    final failed = alerts.hasError && !alerts.hasValue;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: AppSpace.sm),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                RouteSummary(
                  from: widget.route.origin.label,
                  to: widget.route.destination.label,
                  fromCountry: widget.route.origin.countryCode,
                  toCountry: widget.route.destination.countryCode,
                ),
                Text(
                  l.alertSwitchLabel,
                  style: text.bodyMedium?.copyWith(color: c.textSecondary),
                ),
              ],
            ),
          ),
          const SizedBox(width: AppSpace.sm),
          if (failed)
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
    );
  }
}
