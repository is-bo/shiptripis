/// Building a journey.
///
/// A journey is a *chain*, and a chain is the part users get wrong. The first
/// version of this screen asked people to assemble it out of legs, and
/// real-device QA found what that costs: a traveller with Jijel → Paris who
/// wanted Jijel → Algiers → Paris had to delete Paris, add Algiers, and add
/// Paris again, because "add a leg" could only append.
///
/// So the noun changed: the form asks for **stops** — where you start, where
/// you end, and anywhere you stop on the way — and derives the legs between
/// them. The chain is joined by construction rather than by validation:
/// segment *k* runs from stop *k* to stop *k+1*, so leg positions are
/// contiguous, the first leg begins where the journey does, and each leg
/// starts where the last one ended, without anyone having to check.
///
/// The form itself is [JourneyForm], shared with the edit screen. After the
/// first save this screen becomes the publication checklist (identity and each
/// flight or ferry ticket, with their actions) and, once the server confirms
/// publication, the published confirmation. The form is replaced, so Back
/// never returns to a form whose work is already saved.
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/app_state.dart';
import '../../app/router.dart';
import '../../core/api/api_exception.dart';
import '../../core/session/session.dart';
import '../../data/repositories.dart';
import '../../design/components/feedback.dart';
import '../../design/components/forms.dart';
import '../../design/components/navigation.dart';
import '../../design/components/primitives.dart';
import '../../design/components/status.dart';
import '../../design/identity.dart' show DoneMark;
import '../../design/layout/app_scaffold.dart';
import '../../design/tokens.dart';
import '../../domain/journey.dart';
import '../../l10n/app_localizations.dart';
import '../home/setup_prompt.dart';
import 'journey_form.dart';
import 'journey_labels.dart';
import 'journey_route_draft.dart';
import 'trip_moment.dart';

class JourneyCreateScreen extends ConsumerStatefulWidget {
  const JourneyCreateScreen({super.key, this.debugDraft, this.debugNow});

  @visibleForTesting
  final JourneyRouteDraft? debugDraft;
  @visibleForTesting
  final DateTime Function()? debugNow;

  @override
  ConsumerState<JourneyCreateScreen> createState() =>
      _JourneyCreateScreenState();
}

class _JourneyCreateScreenState extends ConsumerState<JourneyCreateScreen> {
  final _notes = TextEditingController();
  late final _draft = widget.debugDraft ?? JourneyRouteDraft();

  bool _busy = false;
  bool _publishing = false;
  Journey? _saved;
  bool _published = false;

  FieldErrorMap _fieldErrors = const FieldErrorMap.empty();

  @override
  void dispose() {
    _notes.dispose();
    _draft.dispose();
    super.dispose();
  }

  /// Performs the create. The form has already validated every step; a
  /// refusal goes back to it so it can open the step that owns it.
  Future<ApiException?> _save() async {
    setState(() {
      _busy = true;
      _fieldErrors = const FieldErrorMap.empty();
    });

    try {
      final journey = await ref
          .read(journeyRepositoryProvider)
          .create(
            startPlaceId: _draft.startPlaceId,
            destinationPlaceId: _draft.destinationPlaceId,
            legs: _draft.toLegDrafts(),
            stops: _draft.toStopDrafts(),
            excludedRoutes: _draft.excludedRoutesWire,
            refusedCategories: _draft.refusedCategoryWire,
            categoryExceptions: _draft.categoryExceptions,
            acceptsFragile: _draft.acceptsFragile,
            maxParcelSize: _draft.maxParcelSize,
            notes: _notes.text.trim(),
          );

      if (!mounted) return null;
      refreshVolatileState(ref);
      // A new journey is a draft, never live. The form gives way to the
      // publication checklist in the same route, so Back never returns to a
      // form whose work is already saved.
      setState(() => _saved = journey);
      return null;
    } on ApiException catch (error) {
      if (mounted) {
        setState(() => _fieldErrors = FieldErrorMap.from(error));
        showRouteRefusalOnLeg(_draft, error);
        AppSnack.failure(
          context,
          error,
          fallback: journeyRouteFailure(context, error),
        );
      }
      return error;
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _openKyc() async {
    await context.openKyc();
  }

  Future<void> _publish() async {
    final journey = _saved;
    if (journey == null || _publishing) return;
    setState(() => _publishing = true);
    try {
      final updated = await ref
          .read(journeyRepositoryProvider)
          .publish(journey.id);
      if (!mounted) return;
      refreshVolatileState(ref);
      setState(() {
        _saved = updated;
        _published = true;
      });
    } on ApiException catch (error) {
      if (!mounted) return;
      AppSnack.failure(
        context,
        error,
        fallback: _publishFailure(context, error),
      );
    } finally {
      if (mounted) setState(() => _publishing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = L.of(context);
    final saved = _saved;
    if (saved != null) {
      // A ticket sent or approved meanwhile changes the checklist, and the
      // last approval can put the trip live while it is open. Until the read
      // answers, the checklist shows what the create call returned.
      final journey = _published
          ? saved
          : ref.watch(journeyDetailProvider(saved.id)).value ?? saved;
      if (journey.status.isLive) {
        return _PublishedTripView(journey: journey);
      }
      final account = ref.watch(accountProvider);
      return _TripPublishChecklist(
        journey: journey,
        kycVerified: account?.isKycVerified ?? false,
        publishing: _publishing,
        onOpenKyc: _openKyc,
        onOpenLegProof: (leg) async {
          await context.openLegProof(journey.id, leg.id);
          if (mounted) ref.invalidate(journeyDetailProvider(journey.id));
        },
        onPublish: _publish,
      );
    }
    return JourneyForm(
      draft: _draft,
      notes: _notes,
      busy: _busy,
      isEditing: false,
      saveLabel: l.journeySaveDraft,
      validateFutureDepartures: true,
      now: widget.debugNow,
      fieldErrors: _fieldErrors,
      onSave: _save,
    );
  }
}

class _TripPublishChecklist extends StatelessWidget {
  const _TripPublishChecklist({
    required this.journey,
    required this.kycVerified,
    required this.publishing,
    required this.onOpenKyc,
    required this.onOpenLegProof,
    required this.onPublish,
  });

  final Journey journey;
  final bool kycVerified;
  final bool publishing;
  final VoidCallback onOpenKyc;
  final ValueChanged<JourneyLeg> onOpenLegProof;
  final VoidCallback onPublish;

  @override
  Widget build(BuildContext context) {
    final l = L.of(context);
    final waiting = journey.awaitsChecks(kycVerified: kycVerified);
    // A trip that goes live by itself has nothing to press meanwhile.
    final byItself = waiting && journey.autoPublish;
    return AppScaffold(
      topBar: AppTopBar(
        title: l.tripPublishChecklistTitle,
        subtitle: byItself
            ? l.tripAutoPublishChecklistBody
            : l.tripPublishChecklistBody,
        showBack: true,
      ),
      footer: byItself
          ? null
          : AppButton(
              label: l.journeyPublish,
              isLoading: publishing,
              onPressed: waiting ? null : onPublish,
            ),
      body: ListView(
        padding: byItself
            ? AppScrollPadding.page(context)
            : AppScrollPadding.pageWithFooter(context),
        children: [
          AppCard(
            child: TripMomentTimes(
              TripMoment.read(
                journey: journey,
                parcels: const [],
                now: DateTime.now(),
              ),
            ),
          ),
          const SizedBox(height: AppSpace.md),
          TripRequirements(
            journey: journey,
            kycVerified: kycVerified,
            onOpenKyc: onOpenKyc,
            onOpenLegProof: onOpenLegProof,
          ),
          if (waiting) ...[
            const SizedBox(height: AppSpace.md),
            AutoPublishChoice(journey: journey),
          ],
        ],
      ),
    );
  }
}

/// Whether the trip goes live by itself once every check is approved. Shown
/// beside the checks, so the traveler sees it before sending a ticket.
class AutoPublishChoice extends ConsumerStatefulWidget {
  const AutoPublishChoice({required this.journey, super.key});

  final Journey journey;

  @override
  ConsumerState<AutoPublishChoice> createState() => _AutoPublishChoiceState();
}

class _AutoPublishChoiceState extends ConsumerState<AutoPublishChoice> {
  /// What was just chosen, until the refreshed trip says the same.
  bool? _chosen;
  bool _busy = false;

  @override
  void didUpdateWidget(AutoPublishChoice old) {
    super.didUpdateWidget(old);
    if (widget.journey.autoPublish == _chosen) _chosen = null;
  }

  Future<void> _choose(bool enabled) async {
    final l = L.of(context);
    setState(() {
      _busy = true;
      _chosen = enabled;
    });
    try {
      final updated = await ref
          .read(journeyRepositoryProvider)
          .setAutoPublish(widget.journey.id, enabled: enabled);
      if (!mounted) return;
      refreshVolatileState(ref);
      if (updated.status.isLive) {
        AppSnack.success(context, l.journeyPublished);
      }
    } on ApiException catch (error) {
      if (!mounted) return;
      setState(() => _chosen = null);
      AppSnack.failure(
        context,
        error,
        fallback: journeyRouteFailure(context, error),
      );
      // The last check may have been approved a moment before.
      if (error.isStale) refreshVolatileState(ref);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = L.of(context);
    final text = Theme.of(context).textTheme;
    final on = _chosen ?? widget.journey.autoPublish;
    return AppCard(
      padding: const EdgeInsets.symmetric(horizontal: AppSpace.lg),
      child: Material(
        type: MaterialType.transparency,
        child: SwitchListTile.adaptive(
          key: const ValueKey('trip-auto-publish'),
          contentPadding: EdgeInsets.zero,
          value: on,
          onChanged: _busy ? null : _choose,
          title: Text(l.tripAutoPublishTitle, style: text.titleSmall),
          subtitle: Text(
            on ? l.tripAutoPublishOn : l.tripAutoPublishOff,
            style: text.bodyMedium?.copyWith(
              color: context.colors.textSecondary,
            ),
          ),
        ),
      ),
    );
  }
}

/// What stands between a saved journey and publication: its details (already
/// saved), identity verification and a ticket for each flight or ferry leg.
/// Every open line carries the action that opens it.
class TripRequirements extends StatelessWidget {
  const TripRequirements({
    required this.journey,
    required this.kycVerified,
    required this.onOpenKyc,
    required this.onOpenLegProof,
    super.key,
  });

  final Journey journey;
  final bool kycVerified;
  final VoidCallback onOpenKyc;
  final ValueChanged<JourneyLeg> onOpenLegProof;

  @override
  Widget build(BuildContext context) {
    final l = L.of(context);
    return AppRowCard(
      children: [
        _RequirementRow(
          icon: Icons.route_outlined,
          title: l.tripPublishTripDetails,
          state: l.tripPublishDone,
          done: true,
        ),
        _RequirementRow(
          key: const ValueKey('trip-publish-kyc'),
          icon: Icons.badge_outlined,
          title: l.tripPublishIdentityCheck,
          state: kycVerified ? l.tripPublishDone : l.kycRequiredForJourney,
          done: kycVerified,
          actionLabel: l.kycStartAction,
          onAction: onOpenKyc,
        ),
        for (final leg in journey.legs)
          if (leg.proofRequired)
            _RequirementRow(
              key: ValueKey('trip-publish-leg-${leg.id}'),
              icon: leg.mode.icon,
              title: journey.legs.length == 1
                  ? l.tripPublishTicket
                  : l.proofLegLabel(
                      leg.position + 1,
                      legOriginLabel(leg),
                      legDestinationLabel(leg),
                    ),
              state: legProofStateStyle(l, leg.proofState).label,
              done: leg.proofState == LegProofState.approved,
              actionLabel: l.tripPublishTicketAction,
              onAction: () => onOpenLegProof(leg),
            ),
      ],
    );
  }
}

/// One thing to have before publishing: ticked, or with the button that gets
/// it.
class _RequirementRow extends StatelessWidget {
  const _RequirementRow({
    required this.icon,
    required this.title,
    required this.state,
    required this.done,
    this.actionLabel,
    this.onAction,
    super.key,
  });

  final IconData icon;
  final String title;
  final String state;
  final bool done;
  final String? actionLabel;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final row = AppRow(
      icon: icon,
      title: title,
      subtitle: state,
      subtitleColor: done ? c.success : null,
      trailing: done
          ? Icon(
              Icons.check_circle_rounded,
              size: AppIconSize.large,
              color: c.success,
            )
          : null,
    );
    if (done || onAction == null) return row;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        row,
        Padding(
          padding: const EdgeInsets.only(bottom: AppSpace.md),
          child: AppButton(
            label: actionLabel!,
            variant: AppButtonVariant.secondary,
            onPressed: onAction,
          ),
        ),
      ],
    );
  }
}

class _PublishedTripView extends StatelessWidget {
  const _PublishedTripView({required this.journey});

  final Journey journey;

  @override
  Widget build(BuildContext context) {
    final l = L.of(context);
    final text = Theme.of(context).textTheme;
    return AppScaffold(
      topBar: AppTopBar(
        title: l.tripPublishedTitle,
        showBack: true,
        showTitle: false,
      ),
      footer: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          AppButton(
            label: l.tripFindParcels,
            icon: Icons.search_rounded,
            onPressed: () =>
                context.openBrowseRequests(carryJourneyId: journey.id),
          ),
          AppButton(
            label: l.tripPublishedManage,
            variant: AppButtonVariant.tertiary,
            onPressed: () => context.openJourney(journey.id),
          ),
        ],
      ),
      body: ListView(
        padding: AppScrollPadding.pageWithFooter(context),
        children: [
          const Center(child: DoneMark()),
          const SizedBox(height: AppSpace.lg),
          Text(
            l.tripPublishedTitle,
            textAlign: TextAlign.center,
            style: text.headlineLarge,
          ),
          const SizedBox(height: AppSpace.sm),
          Text(
            l.tripPublishedBody,
            textAlign: TextAlign.center,
            style: text.bodyLarge?.copyWith(
              color: context.colors.textSecondary,
            ),
          ),
          const SizedBox(height: AppSpace.xxl),
          AppCard(
            child: TripMomentTimes(
              TripMoment.read(
                journey: journey,
                parcels: const [],
                now: DateTime.now(),
              ),
            ),
          ),
          PublishedRoutePrompt.journey(journey: journey),
        ],
      ),
    );
  }
}

/// Copy for the route refusals both the create and edit screens can hit.
///
/// Branching on the machine code, never on the server's English.
String? journeyRouteFailure(BuildContext context, ApiException error) {
  final l = L.of(context);
  return switch (error.code.raw) {
    'journey_leg_mode_unavailable' =>
      error.stringExtra('reason') != null
          ? l.routeErrorSeaRefused
          : l.routeErrorModeUnavailable,
    'journey_stop_invalid' => l.journeyErrorStopInvalid,
    'journey_legs_disconnected' => l.journeyErrorLegsDisconnected,
    'journey_endpoints_mismatch' => l.journeyErrorEndpointsMismatch,
    'journey_leg_endpoints_invalid' => l.journeyErrorLegEndpoints,
    'journey_leg_time_order_invalid' => l.journeyErrorLegTimeOrder,
    'journey_leg_time_invalid' => l.journeyErrorLegTime,
    'journey_leg_arrival_required' => l.journeyErrorLegArrivalRequired,
    'journey_not_editable' => l.journeyEditBlockedStatus,
    'journey_has_dependent_state' => l.journeyEditBlockedDependent,
    'journey_not_owned' => l.journeyErrorNotOwned,
    'journey_leg_not_found' => l.journeyEditStaleRoute,
    'journey_routes_invalid' => l.journeyErrorRoutesInvalid,
    _ => null,
  };
}

/// The publish refusals, each naming the fix instead of a generic failure.
String? _publishFailure(BuildContext context, ApiException error) {
  final l = L.of(context);
  return switch (error.code.raw) {
    'journey_status_not_publishable' => l.journeyErrorNotPublishable,
    'journey_has_no_legs' => l.journeyErrorNoLegs,
    'journey_leg_positions_invalid' => l.journeyErrorLegPositions,
    'journey_leg_time_invalid' => l.journeyErrorLegTime,
    'journey_leg_arrival_required' => l.journeyErrorLegArrivalRequired,
    'journey_legs_disconnected' => l.journeyErrorLegsDisconnected,
    'journey_leg_time_order_invalid' => l.journeyErrorLegTimeOrder,
    'traveler_kyc_not_approved' => l.kycRequiredForJourney,
    'flight_proof_not_approved' ||
    'sea_proof_not_approved' => l.journeyPublishBlockedProof,
    'journey_not_owned' => l.journeyErrorNotOwned,
    _ => journeyRouteFailure(context, error),
  };
}

/// Puts a refused ferry leg back on the leg it belongs to, so its reason shows
/// there and not only in a message at the top.
void showRouteRefusalOnLeg(JourneyRouteDraft draft, ApiException error) {
  if (error.code.raw != 'journey_leg_mode_unavailable') return;
  final position = error.intExtra('leg_position');
  if (position == null) return;
  draft.markSeaRefused(position, error.stringExtra('reason'));
}
