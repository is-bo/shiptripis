/// Shared pieces for route changes: the before/after times, the reasons, and
/// the traveler's section on a journey.
///
/// Nothing here measures a threshold or decides who must agree. The server's
/// `material`, `informed` and `reasons` are drawn as given.
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/app_state.dart';
import '../../app/router.dart';
import '../../core/api/api_exception.dart';
import '../../core/format/locale_formats.dart';
import '../../data/repositories.dart';
import '../../design/components/feedback.dart';
import '../../design/components/primitives.dart';
import '../../design/components/route.dart';
import '../../design/components/status.dart';
import '../../design/tokens.dart';
import '../../design/typography.dart';
import '../../domain/deal.dart' show DealCounterparty;
import '../../domain/journey.dart';
import '../../domain/schedule_change.dart';
import '../../l10n/app_localizations.dart';

String changeReasonText(L l, ChangeReason reason) => switch (reason) {
  ChangeReason.deadline => l.scheduleReasonDeadline,
  ChangeReason.shift => l.scheduleReasonShift,
  ChangeReason.pickup => l.scheduleReasonPickup,
};

/// One line, "Arrival", the old time struck through and the new one in bold.
/// A time that did not move shows once.
class TimeDiffRow extends StatelessWidget {
  const TimeDiffRow({
    required this.label,
    required this.before,
    required this.after,
    this.zone,
    super.key,
  });

  final String label;
  final DateTime? before;
  final DateTime? after;

  /// The IANA zone of the city where this time happens; null is the phone's.
  final String? zone;

  @override
  Widget build(BuildContext context) {
    final locale = Localizations.localeOf(context);
    final text = Theme.of(context).textTheme;
    final c = context.colors;
    String fmt(DateTime when) =>
        LocaleFormats.dateTime(locale, when, zone: zone);

    final moved = before != null && after != null && before != after;
    final shown = after ?? before;

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: AppSpace.xs),
      child: Semantics(
        container: true,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              label,
              style: text.labelMedium?.copyWith(color: c.textTertiary),
            ),
            const SizedBox(height: AppSpace.xs),
            if (shown == null)
              Text('—', style: text.bodyMedium)
            else if (!moved)
              Text(fmt(shown), style: text.bodyMedium)
            else ...[
              Text(
                fmt(before!),
                style: text.bodyMedium?.copyWith(
                  color: c.textTertiary,
                  decoration: TextDecoration.lineThrough,
                ),
              ),
              Text(
                fmt(after!),
                style: text.bodyLarge?.copyWith(fontWeight: FontWeight.w600),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// The legs whose times changed: where, which day, and the old hours struck
/// through over the new ones. Legs that did not change are left out.
class LegChangeList extends StatelessWidget {
  const LegChangeList({
    required this.legs,
    this.departLabel,
    this.arriveLabel,
    this.journey,
    super.key,
  });

  final List<LegTimeChange> legs;

  /// The trip these legs belong to, for the flags of its cities.
  final Journey? journey;

  /// Whose times these are: "You leave", "You arrive".
  final String? departLabel;
  final String? arriveLabel;

  @override
  Widget build(BuildContext context) {
    final changed = [
      for (final leg in legs)
        if (leg.changed) leg,
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final (i, leg) in changed.indexed) ...[
          if (i > 0) const Divider(height: AppSpace.x3l),
          _LegChange(
            leg,
            departLabel: departLabel,
            arriveLabel: arriveLabel,
            own: journey?.legs.where((own) => own.id == leg.legId).firstOrNull,
          ),
        ],
      ],
    );
  }
}

class _LegChange extends StatelessWidget {
  const _LegChange(this.leg, {this.departLabel, this.arriveLabel, this.own});

  final LegTimeChange leg;
  final JourneyLeg? own;
  final String? departLabel;
  final String? arriveLabel;

  @override
  Widget build(BuildContext context) {
    final l = L.of(context);
    final c = context.colors;
    final text = Theme.of(context).textTheme;
    final locale = Localizations.localeOf(context);
    final day = switch (leg.departAfter) {
      null => null,
      final departs => LocaleFormats.dayMonth(
        locale,
        departs,
        zone: leg.originTimeZone,
      ),
    };

    /// The hour alone while it falls on the day named above; the day with it
    /// when it does not.
    Widget end(
      String label,
      DateTime? before,
      DateTime? after,
      String? zone, {
      bool last = false,
    }) {
      String words(DateTime at) =>
          LocaleFormats.dayMonth(locale, at, zone: zone) == day
          ? LocaleFormats.time(locale, at, zone: zone)
          : LocaleFormats.dateTime(locale, at, zone: zone);
      final shown = after ?? before;
      final otherDay =
          shown != null &&
          LocaleFormats.dayMonth(locale, shown, zone: zone) != day;
      return Semantics(
        container: true,
        child: Column(
          crossAxisAlignment: last
              ? CrossAxisAlignment.end
              : CrossAxisAlignment.start,
          children: [
            Text(
              label,
              style: text.bodyMedium?.copyWith(color: c.textSecondary),
            ),
            if (before != null && after != null && before != after)
              Text(
                words(before),
                textAlign: last ? TextAlign.end : null,
                style: text.bodyMedium?.copyWith(
                  color: c.textSecondary,
                  decoration: TextDecoration.lineThrough,
                ),
              ),
            Text(
              shown == null
                  ? '—'
                  : LocaleFormats.time(locale, shown, zone: zone),
              style: AppTypography.money(
                context,
                color: c.textPrimary,
                size: AppTypography.title,
                weight: 700,
              ),
            ),
            if (otherDay)
              Text(
                LocaleFormats.dayMonth(locale, shown, zone: zone),
                style: text.titleSmall,
              ),
          ],
        ),
      );
    }

    final beside = hasRoomBeside(context);
    final route = RouteSummary(
      from: leg.originName,
      to: leg.destinationName,
      fromCountry: own?.originPlace?.countryCode,
      toCountry: own?.destinationPlace?.countryCode,
      style: text.titleSmall,
    );
    final date = day == null
        ? null
        : Text(day, style: text.titleSmall?.copyWith(color: c.textSecondary));

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(child: route),
            if (date != null && beside) ...[
              const SizedBox(width: AppSpace.sm),
              date,
            ],
          ],
        ),
        if (date != null && !beside) date,
        const Divider(height: AppSpace.xxl),
        Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Expanded(
              child: end(
                departLabel ?? l.scheduleDeparture,
                leg.departBefore,
                leg.departAfter,
                leg.originTimeZone,
              ),
            ),
            Padding(
              padding: const EdgeInsets.all(AppSpace.sm),
              child: ExcludeSemantics(
                child: Icon(leg.mode.icon, color: c.modeFlight),
              ),
            ),
            Expanded(
              child: end(
                arriveLabel ?? l.scheduleArrival,
                leg.arriveBefore,
                leg.arriveAfter,
                leg.destinationTimeZone,
                last: true,
              ),
            ),
          ],
        ),
      ],
    );
  }
}

/// The person behind an affected parcel, when the traveler's own list of
/// deliveries names them.
DealCounterparty? affectedSender(WidgetRef ref, AffectedParcel parcel) => ref
    .watch(currentDealsProvider)
    .value
    ?.where((deal) => deal.id == parcel.dealId)
    .firstOrNull
    ?.counterparty;

/// The sender's name, else the parcel's tracking number, else "A parcel".
String affectedParcelName(L l, WidgetRef ref, AffectedParcel parcel) {
  final name = affectedSender(ref, parcel)?.name.trim() ?? '';
  return name.isNotEmpty
      ? name
      : parcel.trackingNumber ?? l.scheduleParcelFallback;
}

// ---------------------------------------------------------------------------
// The traveler's section on the journey
// ---------------------------------------------------------------------------

String? scheduleFailureMessage(L l, ApiException error) {
  if (error.kind == ApiFailureKind.offline ||
      error.kind == ApiFailureKind.timeout) {
    return l.scheduleErrorOffline;
  }
  return switch (error.code.raw) {
    'journey_not_owned' => l.journeyErrorNotOwned,
    'journey_not_reschedulable' => l.scheduleErrorNotReschedulable,
    'schedule_change_empty' => l.scheduleErrorEmpty,
    'schedule_change_pending' => l.scheduleErrorPending,
    'leg_already_arrived' => l.scheduleErrorLegArrived,
    'leg_already_departed' => l.scheduleErrorLegDeparted,
    'leg_departure_in_past' => l.scheduleErrorDepartureInPast,
    'schedule_change_invalid' ||
    'journey_leg_time_invalid' => l.journeyErrorLegTime,
    'journey_leg_arrival_required' => l.journeyErrorLegArrivalRequired,
    'journey_leg_time_order_invalid' => l.journeyErrorLegTimeOrder,
    'schedule_change_not_found' ||
    'schedule_change_not_pending' => l.scheduleErrorNotWaiting,
    _ => null,
  };
}

/// "Change times", and the state of the change that is waiting.
class ScheduleChangeSection extends ConsumerStatefulWidget {
  const ScheduleChangeSection({required this.journeyId, super.key});

  final int journeyId;

  @override
  ConsumerState<ScheduleChangeSection> createState() =>
      _ScheduleChangeSectionState();
}

class _ScheduleChangeSectionState extends ConsumerState<ScheduleChangeSection> {
  bool _busy = false;

  Future<void> _withdraw(ScheduleChange change) async {
    final l = L.of(context);
    setState(() => _busy = true);
    try {
      await ref
          .read(journeyRepositoryProvider)
          .withdrawScheduleChange(widget.journeyId, change.id);
      if (!mounted) return;
      ref.invalidate(journeyScheduleChangesProvider(widget.journeyId));
      AppSnack.success(context, l.scheduleWithdrawn);
    } on ApiException catch (error) {
      if (!mounted) return;
      ref.invalidate(journeyScheduleChangesProvider(widget.journeyId));
      AppSnack.failure(
        context,
        error,
        fallback: scheduleFailureMessage(l, error),
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = L.of(context);
    final changes = ref.watch(journeyScheduleChangesProvider(widget.journeyId));
    // Optional: a failure here must not take the journey page with it.
    final list = changes.value;
    if (list == null) return const SizedBox.shrink();

    final waiting = list.where((c) => c.isWaiting).firstOrNull;
    final latest = list.firstOrNull;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SectionHeader(title: l.scheduleSectionTitle),
        if (waiting != null)
          _WaitingCard(
            change: waiting,
            busy: _busy,
            onWithdraw: () => _withdraw(waiting),
          )
        else ...[
          if (latest != null && latest.status == ScheduleChangeStatus.withdrawn)
            Padding(
              padding: const EdgeInsets.only(bottom: AppSpace.md),
              child: InfoNotice(
                message: latest.withdrawnBy == 'no_longer_valid'
                    ? l.scheduleWithdrawnNoLongerValid
                    : l.scheduleWithdrawnByYou,
                tone: StatusTone.neutral,
                icon: Icons.event_busy_outlined,
              ),
            ),
          Text(
            l.scheduleSectionIntro,
            style: Theme.of(context).textTheme.bodyMedium?.copyWith(
              color: context.colors.textSecondary,
            ),
          ),
          const SizedBox(height: AppSpace.md),
          AppButton(
            label: l.scheduleChangeAction,
            icon: Icons.edit_calendar_outlined,
            variant: AppButtonVariant.secondary,
            onPressed: () => context.openChangeTimes(widget.journeyId),
          ),
        ],
        const SizedBox(height: AppSpace.lg),
      ],
    );
  }
}

class _WaitingCard extends ConsumerWidget {
  const _WaitingCard({
    required this.change,
    required this.busy,
    required this.onWithdraw,
  });

  final ScheduleChange change;
  final bool busy;
  final VoidCallback onWithdraw;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = L.of(context);
    final text = Theme.of(context).textTheme;
    final c = context.colors;
    final asked = change.parcels.where((p) => p.material).toList();

    return AppCard(
      accent: StatusTone.waiting,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          StatusPill(
            label: l.scheduleWaitingPill(change.waitingFor),
            tone: StatusTone.waiting,
            icon: Icons.hourglass_top_rounded,
            compact: true,
          ),
          const SizedBox(height: AppSpace.md),
          Text(l.scheduleWaitingBody, style: text.bodyMedium),
          const SizedBox(height: AppSpace.lg),
          LegChangeList(
            legs: change.legs,
            departLabel: l.scheduleYouLeave,
            arriveLabel: l.scheduleYouArrive,
          ),
          if (asked.isNotEmpty) ...[
            const Divider(height: AppSpace.lg),
            Text(l.scheduleSendersTitle, style: text.titleSmall),
            const SizedBox(height: AppSpace.sm),
            for (final parcel in asked)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: AppSpace.xs),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        affectedParcelName(l, ref, parcel),
                        style: text.bodyMedium,
                      ),
                    ),
                    Text(
                      switch (parcel.consent) {
                        ConsentState.accepted => l.scheduleConsentAccepted,
                        ConsentState.declined => l.scheduleConsentDeclined,
                        _ => l.scheduleConsentPending,
                      },
                      style: text.bodySmall?.copyWith(
                        color: parcel.consent == ConsentState.declined
                            ? c.danger
                            : c.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
          ],
          const SizedBox(height: AppSpace.lg),
          AppButton(
            label: l.scheduleWithdrawAction,
            variant: AppButtonVariant.tertiary,
            isLoading: busy,
            onPressed: onWithdraw,
          ),
        ],
      ),
    );
  }
}

/// An inset group that spans the page: [AppInsetGroup] shrinks to its content.
class FullWidthGroup extends StatelessWidget {
  const FullWidthGroup({required this.child, super.key});

  final Widget child;

  @override
  Widget build(BuildContext context) => SizedBox(
    width: double.infinity,
    child: AppInsetGroup(child: child),
  );
}
