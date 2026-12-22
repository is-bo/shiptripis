/// Profile → Route alerts.
///
/// A route alert is a standing question: "tell me when a trip, or a request,
/// appears on this route". The server fans it out and caps it at one
/// notification per alert every six hours, so this screen only lists the
/// member's alerts, adds one and removes one. Following one person is created
/// from their page and shows here with their name.
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/discovery_state.dart';
import '../../app/router.dart';
import '../../core/session/session.dart';
import '../../data/discovery_repository.dart';
import '../../design/components/feedback.dart';
import '../../design/components/forms.dart';
import '../../design/components/navigation.dart';
import '../../design/components/primitives.dart';
import '../../design/components/route.dart';
import '../../design/components/sheets.dart';
import '../../design/layout/app_scaffold.dart';
import '../../design/tokens.dart';
import '../../domain/public_discovery.dart';
import '../../l10n/app_localizations.dart';
import '../common/traveler_candidate_card.dart' show travelerInitial;
import '../common/formatters.dart';
import 'discovery_actions.dart';
import 'discovery_widgets.dart';

class AlertsScreen extends ConsumerWidget {
  const AlertsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = L.of(context);
    final alerts = ref.watch(routeAlertsProvider);
    final count = alerts.value?.length ?? 0;

    return AppScaffold(
      topBar: AppTopBar(
        title: count == 0 ? l.alertsTitle : l.alertsWatchingTitle(count),
        showBack: true,
      ),
      footer: count == 0
          ? null
          : AppButton(
              label: l.alertWatchAnother,
              icon: Icons.add_rounded,
              onPressed: () => showRouteAlertForm(context, ref),
            ),
      body: DiscoverySection<List<RouteAlert>>(
        value: alerts,
        onRetry: () => ref.invalidate(routeAlertsProvider),
        skeleton: ListView(
          padding: AppScrollPadding.page(context),
          children: const [SkeletonCardList(count: 3)],
        ),
        data: (data) => RefreshIndicator(
          onRefresh: () async => ref.invalidate(routeAlertsProvider),
          child: data.isEmpty
              ? ListView(
                  physics: const AlwaysScrollableScrollPhysics(),
                  children: [
                    AppEmptyState(
                      title: l.alertsEmptyTitle,
                      body: l.alertsEmptyBody,
                      icon: Icons.notifications_none_rounded,
                      actionLabel: l.alertAdd,
                      onAction: () => showRouteAlertForm(context, ref),
                    ),
                  ],
                )
              : ListView(
                  physics: const AlwaysScrollableScrollPhysics(),
                  padding: AppScrollPadding.pageWithFooter(context),
                  children: [
                    Text(
                      l.alertsIntro,
                      style: Theme.of(context).textTheme.bodyLarge?.copyWith(
                        color: context.colors.textSecondary,
                      ),
                    ),
                    const SizedBox(height: AppSpace.lg),
                    AppRowCard(
                      children: [
                        for (final alert in data)
                          _AlertRow(key: ValueKey(alert.id), alert: alert),
                      ],
                    ),
                  ],
                ),
        ),
      ),
    );
  }
}

/// Opens the route alert form, optionally prefilled with a watch and the two
/// cities; every field stays editable and nothing is sent until the member
/// submits it. The list is re-read only when the form was saved for the same
/// signed-in account on a still-mounted context.
Future<void> showRouteAlertForm(
  BuildContext context,
  WidgetRef ref, {
  AlertWatch watches = AlertWatch.trips,
  PlaceRef? origin,
  PlaceRef? destination,
}) async {
  final account = ref.read(accountSessionProvider);
  if (account == null) return;
  final created = await showAppSheet<bool>(
    context,
    fullHeight: false,
    builder: (_) => _AddAlertSheet(
      session: account,
      watches: watches,
      origin: origin,
      destination: destination,
    ),
  );
  if (created == true &&
      context.mounted &&
      ref.read(accountSessionProvider) == account) {
    ref.invalidate(routeAlertsProvider);
    AppSnack.success(context, L.of(context).alertSaved);
  }
}

class _AlertRow extends ConsumerStatefulWidget {
  const _AlertRow({required this.alert, super.key});

  final RouteAlert alert;

  @override
  ConsumerState<_AlertRow> createState() => _AlertRowState();
}

class _AlertRowState extends ConsumerState<_AlertRow> {
  bool _busy = false;

  void _open() {
    final alert = widget.alert;
    final person = alert.subjectProfileId;
    if (person != null) {
      context.openPerson(person);
    } else if (alert.watches == AlertWatch.trips) {
      context.openBrowseTrips(alertId: alert.id);
    } else {
      context.openBrowseRequests(alertId: alert.id);
    }
  }

  Future<void> _remove() async {
    final l = L.of(context);
    setState(() => _busy = true);
    try {
      await ref.read(discoveryRepositoryProvider).deleteAlert(widget.alert.id);
      ref.invalidate(routeAlertsProvider);
      if (mounted) AppSnack.success(context, l.alertRemoved);
    } on Object catch (error) {
      if (!mounted) return;
      setState(() => _busy = false);
      AppSnack.failure(
        context,
        error,
        fallback: discoveryFailureMessage(context, error),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = L.of(context);
    final c = context.colors;
    final text = Theme.of(context).textTheme;
    final alert = widget.alert;
    final stops = placeStops([alert.origin, alert.destination]);
    final watching = alert.followsPerson
        ? l.alertFollowing(alert.subjectName ?? '')
        : alert.watches == AlertWatch.trips
        ? l.alertWatchesTrips
        : l.alertWatchesRequests;

    return Row(
      children: [
        Expanded(
          child: Semantics(
            button: true,
            label:
                '$watching, '
                '${routeSemanticLabel(stops: stops, locale: Localizations.localeOf(context))}',
            excludeSemantics: true,
            onTap: _busy ? null : _open,
            child: InkWell(
              onTap: _busy ? null : _open,
              borderRadius: AppRadius.rSm,
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: AppSpace.md),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    RouteSummary(
                      from: alert.origin.label,
                      to: alert.destination.label,
                      fromCountry: alert.origin.countryCode,
                      toCountry: alert.destination.countryCode,
                    ),
                    const SizedBox(height: AppSpace.xs),
                    Row(
                      children: [
                        if (alert.followsPerson) ...[
                          AppAvatar(
                            initials: travelerInitial(alert.subjectName ?? ''),
                            name: alert.subjectName ?? '',
                            photo: alert.subjectPhoto,
                            size: 20,
                          ),
                          const SizedBox(width: AppSpace.sm),
                        ],
                        Expanded(
                          child: Text(
                            watching,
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
            ),
          ),
        ),
        AppIconButton(
          icon: Icons.close_rounded,
          label: l.alertRemoveA11y(
            routeWords(
              Localizations.localeOf(context),
              alert.origin.label,
              alert.destination.label,
            ),
          ),
          onPressed: _busy ? null : _remove,
        ),
      ],
    );
  }
}

/// Create a route alert: what to watch, and between which two cities.
class _AddAlertSheet extends ConsumerStatefulWidget {
  const _AddAlertSheet({
    required this.session,
    required this.watches,
    this.origin,
    this.destination,
  });

  final AccountSession session;
  final AlertWatch watches;
  final PlaceRef? origin;
  final PlaceRef? destination;

  @override
  ConsumerState<_AddAlertSheet> createState() => _AddAlertSheetState();
}

class _AddAlertSheetState extends ConsumerState<_AddAlertSheet> {
  late AlertWatch _watches = widget.watches;
  late PlaceRef? _origin = widget.origin;
  late PlaceRef? _destination = widget.destination;
  bool _busy = false;
  String? _error;

  bool get _ownsSession => ref.read(accountSessionProvider) == widget.session;

  Future<void> _pick({required bool origin}) async {
    if (_busy || !_ownsSession) return;
    final l = L.of(context);
    final place = await context.pickCanonicalPlace(
      title: origin ? l.browseFilterFrom : l.browseFilterTo,
      current: (origin ? _origin : _destination)?.toLocality(),
    );
    if (place == null || !mounted || !_ownsSession || _busy) return;
    final city = PlaceRef.forAlert(place);
    if (city == null) return;
    setState(() {
      if (origin) {
        _origin = city;
      } else {
        _destination = city;
      }
      _error = null;
    });
  }

  Future<void> _create() async {
    final origin = _origin;
    final destination = _destination;
    if (_busy ||
        origin == null ||
        destination == null ||
        origin.placeId <= 0 ||
        destination.placeId <= 0 ||
        origin.placeId == destination.placeId ||
        !_ownsSession) {
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await ref
          .read(discoveryRepositoryProvider)
          .createAlert(
            watches: _watches,
            originPlaceId: origin.placeId,
            destinationPlaceId: destination.placeId,
          );
      if (mounted && _ownsSession) Navigator.of(context).pop(true);
    } on Object catch (error) {
      if (!mounted) return;
      if (!_ownsSession) {
        setState(() => _busy = false);
        return;
      }
      setState(() {
        _busy = false;
        _error = discoveryFailureMessage(context, error);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    if (ref.watch(accountSessionProvider) != widget.session) {
      return const SizedBox.shrink();
    }
    final l = L.of(context);
    final origin = _origin;
    final destination = _destination;
    final sameCity =
        origin != null &&
        destination != null &&
        origin.placeId > 0 &&
        origin.placeId == destination.placeId;
    final ready =
        origin != null &&
        destination != null &&
        origin.placeId > 0 &&
        destination.placeId > 0 &&
        !sameCity;
    final notice = _error ?? (sameCity ? l.alertSameCity : null);

    return AppSheet(
      title: l.alertAddTitle,
      subtitle: l.alertAddSubtitle,
      footer: AppButton(
        label: l.alertCreate,
        isLoading: _busy,
        onPressed: ready && !_busy ? _create : null,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          AppSegmentedChoice<AlertWatch>(
            label: l.alertWatchLabel,
            selected: _watches,
            enabled: !_busy,
            onSelect: (value) {
              if (_busy) return;
              setState(() => _watches = value);
            },
            options: [
              AppChoice(
                value: AlertWatch.trips,
                label: l.alertWatchesTrips,
                icon: Icons.flight_takeoff_rounded,
              ),
              AppChoice(
                value: AlertWatch.requests,
                label: l.alertWatchesRequests,
                icon: Icons.inventory_2_outlined,
              ),
            ],
          ),
          const SizedBox(height: AppSpace.lg),
          AppSelectField(
            label: l.browseFilterFrom,
            placeholder: l.alertPickCity,
            value: _origin?.label,
            icon: Icons.trip_origin_rounded,
            enabled: !_busy,
            onTap: () => _pick(origin: true),
          ),
          const SizedBox(height: AppSpace.md),
          AppSelectField(
            label: l.browseFilterTo,
            placeholder: l.alertPickCity,
            value: _destination?.label,
            icon: Icons.place_outlined,
            enabled: !_busy,
            onTap: () => _pick(origin: false),
          ),
          if (notice != null) ...[
            const SizedBox(height: AppSpace.md),
            InfoNotice(message: notice, icon: Icons.info_outline_rounded),
          ],
        ],
      ),
    );
  }
}
