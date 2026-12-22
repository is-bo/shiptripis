/// A quiet, one-at-a-time setup suggestion, shown by a screen whose caller
/// already decided the viewer is eligible for it. The widget itself only
/// checks that a member is signed in.
///
/// Showing it claims a per-account slot in the token store: closing it and
/// acting on it both hide it at once, and no suggestion returns to that
/// account for fourteen days. A changed filter is a different prompt, so the
/// old one never stays on screen.
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/app_state.dart';
import '../../app/discovery_state.dart';
import '../../app/router.dart';
import '../../core/session/session.dart';
import '../../core/time/clock.dart';
import '../../design/components/primitives.dart';
import '../../design/tokens.dart';
import '../../domain/account.dart';
import '../../domain/delivery_request.dart';
import '../../domain/journey.dart';
import '../../domain/public_discovery.dart';
import '../../l10n/app_localizations.dart';
import '../discovery/alerts_screen.dart';

enum SetupSuggestion { usualRoutes, trips, requests, travelerId }

class SetupPrompt extends ConsumerStatefulWidget {
  const SetupPrompt({
    super.key,
    required this.suggestion,
    this.origin,
    this.destination,
  });

  final SetupSuggestion suggestion;
  final PlaceRef? origin;
  final PlaceRef? destination;

  @override
  ConsumerState<SetupPrompt> createState() => _SetupPromptState();
}

/// One prompt state per account, suggestion and route: a change builds a new
/// [SetupPrompt], so nothing claimed or started carries over.
ValueKey<Object?> _promptKey(
  AccountSession session,
  SetupSuggestion suggestion,
  PlaceRef? origin,
  PlaceRef? destination,
) => ValueKey((session, suggestion, origin?.placeId, destination?.placeId));

class _SetupPromptState extends ConsumerState<SetupPrompt> {
  bool _started = false;
  bool _visible = false;
  bool _acted = false;
  AccountSession? _account;

  void _maybeClaim(AccountSession? account) {
    if (_started || account == null) return;
    if (ModalRoute.of(context)?.isCurrent != true) return;
    if (!TickerMode.valuesOf(context).enabled) return;
    _started = true;
    _claim(account);
  }

  Future<void> _claim(AccountSession account) async {
    final now = ref.read(clockProvider)();
    final claimed = await ref
        .read(tokenStoreProvider)
        .claimSetupPrompt(account.accountId, now);
    if (!mounted) return;
    if (ref.read(accountSessionProvider) != account) return;
    if (!claimed) return;
    setState(() {
      _account = account;
      _visible = true;
    });
  }

  void _dismiss() {
    if (!_visible) return;
    setState(() => _visible = false);
  }

  Future<void> _act() async {
    if (_acted || !_visible) return;
    final account = _account;
    if (account == null || ref.read(accountSessionProvider) != account) {
      setState(() => _visible = false);
      return;
    }
    _acted = true;
    final suggestion = widget.suggestion;
    final origin = widget.origin;
    final destination = widget.destination;
    setState(() => _visible = false);
    switch (suggestion) {
      case SetupSuggestion.usualRoutes:
        context.openPublicProfile();
      case SetupSuggestion.travelerId:
        context.openKyc();
      case SetupSuggestion.trips:
        await showRouteAlertForm(
          context,
          ref,
          watches: AlertWatch.trips,
          origin: origin,
          destination: destination,
        );
      case SetupSuggestion.requests:
        await showRouteAlertForm(
          context,
          ref,
          watches: AlertWatch.requests,
          origin: origin,
          destination: destination,
        );
    }
  }

  @override
  Widget build(BuildContext context) {
    final account = ref.watch(accountSessionProvider);
    _maybeClaim(account);
    if (!_visible || account != _account) return const SizedBox.shrink();

    final l = L.of(context);
    final c = context.colors;
    final text = Theme.of(context).textTheme;
    final (title, body, action) = switch (widget.suggestion) {
      SetupSuggestion.usualRoutes => (
        l.setupUsualRoutesTitle,
        l.setupUsualRoutesBody,
        l.setupAddRoutes,
      ),
      SetupSuggestion.trips => (
        l.setupTripsTitle,
        l.setupTripsBody,
        l.setupReviewAlert,
      ),
      SetupSuggestion.requests => (
        l.setupRequestsTitle,
        l.setupRequestsBody,
        l.setupReviewAlert,
      ),
      SetupSuggestion.travelerId => (
        l.setupTravelerTitle,
        l.setupTravelerBody,
        l.setupVerifyIdentity,
      ),
    };

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: AppSpace.md),
      child: AppCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    title,
                    style: text.titleSmall?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                IconButton(
                  icon: const Icon(Icons.close_rounded, size: 20),
                  color: c.textSecondary,
                  tooltip: l.actionNotNow,
                  onPressed: _dismiss,
                ),
              ],
            ),
            const SizedBox(height: AppSpace.xs),
            Text(body, style: text.bodySmall?.copyWith(color: c.textSecondary)),
            const SizedBox(height: AppSpace.md),
            AppButton(
              label: action,
              variant: AppButtonVariant.secondary,
              onPressed: _act,
            ),
          ],
        ),
      ),
    );
  }
}

/// A value that is loaded, not loading, and not a failure. A stale value from
/// another account is dropped by [AccountScopedValue.ofCurrentAccount].
T? _loaded<T>(AsyncValue<T> value) =>
    value.isLoading || value.hasError ? null : value.value;

/// True when [filter] names two distinct cities: the only shape a route alert
/// suggestion can be made for.
bool hasCityPair(BrowseFilter filter) {
  final origin = filter.origin;
  final destination = filter.destination;
  return origin != null &&
      destination != null &&
      origin.placeId > 0 &&
      destination.placeId > 0 &&
      origin.placeId != destination.placeId;
}

/// The server's cap on active route alerts for one member; person alerts count
/// toward it.
const _maxRouteAlerts = 10;

/// Home's usual-routes suggestion: a signed-in member whose public profile is
/// visible, has no usual routes and has nothing waiting on them.
class HomeSetupPrompt extends ConsumerWidget {
  const HomeSetupPrompt({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (ref.watch(isGuestProvider)) return const SizedBox.shrink();
    final session = ref.watch(accountSessionProvider);
    final account = ref.watch(accountProvider);
    if (session == null || account == null) return const SizedBox.shrink();

    final profileValue = ref.watch(ownProfileProvider).ofCurrentAccount;
    // Watch attention reads in parallel with the profile so HomeSetupPrompt
    // never starts them only after the profile resolves.
    final attentionReady = ref.watch(attentionReadyProvider);
    final attention = ref.watch(attentionProvider);
    if (!profileValue.hasValue || profileValue.hasError) {
      return const SizedBox.shrink();
    }
    final profile = profileValue.requireValue;
    if (profile.state != OwnProfileState.visible ||
        !profile.isDiscoverable ||
        profile.showPrompt ||
        profile.usualRoutes.isNotEmpty) {
      return const SizedBox.shrink();
    }
    if (!attentionReady || attention.isNotEmpty) {
      return const SizedBox.shrink();
    }
    return SetupPrompt(
      key: _promptKey(session, SetupSuggestion.usualRoutes, null, null),
      suggestion: SetupSuggestion.usualRoutes,
    );
  }
}

/// Whether "tell me when someone posts here" can be offered for a search.
enum RouteAlertOffer { no, open, covered }

/// A member's alerts are read only when the search could lead to one: a pair
/// of cities, no category (an alert cannot watch one), a role that can use it.
/// A guest is asked for an account first, so nothing private is read.
RouteAlertOffer routeAlertOffer(
  WidgetRef ref,
  BrowseFilter filter,
  AlertWatch watches,
) {
  if (!hasCityPair(filter) || filter.category != null) {
    return RouteAlertOffer.no;
  }
  if (ref.watch(isGuestProvider)) return RouteAlertOffer.open;
  final role = ref.watch(accountProvider)?.role;
  final allowed = watches == AlertWatch.trips ? role?.canSend : role?.canTravel;
  if (allowed != true) return RouteAlertOffer.no;
  final alerts = _loaded(ref.watch(routeAlertsProvider).ofCurrentAccount);
  if (alerts == null) return RouteAlertOffer.no;
  final covered = alerts.any(
    (alert) =>
        !alert.followsPerson &&
        alert.watches == watches &&
        alert.origin.placeId == filter.origin!.placeId &&
        alert.destination.placeId == filter.destination!.placeId,
  );
  if (covered) return RouteAlertOffer.covered;
  // A full list cannot add another alert; a suggestion would only fail.
  return alerts.length >= _maxRouteAlerts
      ? RouteAlertOffer.no
      : RouteAlertOffer.open;
}

/// Browse's route-alert or traveler-ID suggestion, shown above a list only
/// when it applies. Private reads happen only when the viewer and the filter
/// can produce a suggestion; a guest, a partial filter or an unrelated viewer
/// reads nothing private.
class BrowseSetupPrompt extends ConsumerWidget {
  const BrowseSetupPrompt({
    super.key,
    required this.filter,
    required this.watches,
  });

  final BrowseFilter filter;
  final AlertWatch watches;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (ref.watch(isGuestProvider)) return const SizedBox.shrink();
    final session = ref.watch(accountSessionProvider);
    final account = ref.watch(accountProvider);
    if (session == null || account == null) return const SizedBox.shrink();

    if (hasCityPair(filter)) {
      if (routeAlertOffer(ref, filter, watches) != RouteAlertOffer.open) {
        return const SizedBox.shrink();
      }
      final origin = filter.origin!;
      final destination = filter.destination!;
      final suggestion = watches == AlertWatch.trips
          ? SetupSuggestion.trips
          : SetupSuggestion.requests;
      return SetupPrompt(
        key: _promptKey(session, suggestion, origin, destination),
        suggestion: suggestion,
        origin: origin,
        destination: destination,
      );
    }

    if (watches != AlertWatch.requests || !filter.isEmpty) {
      return const SizedBox.shrink();
    }
    if (!account.role.canTravel ||
        account.isKycVerified ||
        account.kycStatus != KycStatus.unverified) {
      return const SizedBox.shrink();
    }
    final journeys = _loaded(ref.watch(myJourneysProvider));
    if (journeys == null ||
        journeys.any((journey) => !journey.status.isFinished)) {
      return const SizedBox.shrink();
    }
    return SetupPrompt(
      key: _promptKey(session, SetupSuggestion.travelerId, null, null),
      suggestion: SetupSuggestion.travelerId,
    );
  }
}

/// True when the public listings page is open for this account and has
/// answered: results or an empty list, never switched off or unreadable.
bool _publicPageReady<T>(AsyncValue<DiscoveryPage<T>> value) {
  final page = _loaded(value);
  return page != null &&
      (page.state == DiscoveryTierState.results ||
          page.state == DiscoveryTierState.empty);
}

/// The route-alert suggestion offered right after a journey goes live or a
/// paid parcel is published: watch this route for the other side. Only the
/// owner sees it, only on a live route that still carries the whole trip, and
/// only once the matching public page is open for the account.
class PublishedRoutePrompt extends ConsumerWidget {
  const PublishedRoutePrompt.journey({super.key, required Journey journey})
    : _journey = journey,
      _request = null;

  const PublishedRoutePrompt.parcel({
    super.key,
    required DeliveryRequest request,
  }) : _journey = null,
       _request = request;

  final Journey? _journey;
  final DeliveryRequest? _request;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (ref.watch(isGuestProvider)) return const SizedBox.shrink();
    final account = ref.watch(accountProvider);
    if (account == null) return const SizedBox.shrink();

    final journey = _journey;
    final request = _request;
    final PlaceRef? origin;
    final PlaceRef? destination;
    final AlertWatch watches;
    if (journey != null) {
      final carriesFullRoute =
          journey.routes.isEmpty ||
          journey.routes.any(
            (route) =>
                route.enabled &&
                route.pickup == 0 &&
                route.dropoff == journey.legs.length,
          );
      if (journey.travelerId != account.id ||
          !account.role.canTravel ||
          journey.status != JourneyStatus.active ||
          !carriesFullRoute) {
        return const SizedBox.shrink();
      }
      origin = PlaceRef.forAlert(journey.startPlace);
      destination = PlaceRef.forAlert(journey.destinationPlace);
      watches = AlertWatch.requests;
    } else if (request != null) {
      if (request.senderId != account.id ||
          !account.role.canSend ||
          request.status != RequestStatus.open ||
          request.isTargeted ||
          request.deadlinePassed) {
        return const SizedBox.shrink();
      }
      origin = PlaceRef.forAlert(request.pickupPlace);
      destination = PlaceRef.forAlert(request.deliveryPlace);
      watches = AlertWatch.trips;
    } else {
      return const SizedBox.shrink();
    }

    if (origin == null || destination == null) return const SizedBox.shrink();
    final filter = BrowseFilter(origin: origin, destination: destination);
    if (!hasCityPair(filter)) return const SizedBox.shrink();

    final ready = watches == AlertWatch.trips
        ? _publicPageReady(
            ref.watch(previewTripsProvider(null)).ofCurrentAccount,
          )
        : _publicPageReady(
            ref.watch(previewRequestsProvider(null)).ofCurrentAccount,
          );
    if (!ready) return const SizedBox.shrink();
    return BrowseSetupPrompt(filter: filter, watches: watches);
  }
}
