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
import '../../design/components/route.dart';
import '../../design/components/status.dart';
import '../../design/layout/app_scaffold.dart';
import '../../design/tokens.dart';
import '../../domain/journey.dart';
import '../../l10n/app_localizations.dart';
import '../home/setup_prompt.dart';
import 'journey_form.dart';
import 'journey_labels.dart';
import 'journey_route_draft.dart';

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

  Future<void> _openLegProof(JourneyLeg leg) async {
    final journey = _saved;
    if (journey == null) return;
    await context.openLegProof(journey.id, leg.id);
    if (!mounted) return;
    // A ticket uploaded or reviewed on the proof screen changes the checklist.
    try {
      final updated = await ref
          .read(journeyRepositoryProvider)
          .byId(journey.id);
      if (mounted) setState(() => _saved = updated);
    } on Object {
      // Keep showing the checklist the create call returned; the server will
      // still decide when Publish is pressed.
    }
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
      if (_published) return _PublishedTripView(journey: saved);
      final account = ref.watch(accountProvider);
      return _TripPublishChecklist(
        journey: saved,
        kycVerified: account?.isKycVerified ?? false,
        publishing: _publishing,
        onOpenKyc: _openKyc,
        onOpenLegProof: _openLegProof,
        onPublish: _publish,
      );
    }
    return JourneyForm(
      title: l.journeyCreateTitle,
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

/// What stands between a saved journey and publication: its details (already
/// saved), identity verification and a ticket for each flight or ferry leg.
/// Every open line carries the action that opens it; Publish is live only
/// once nothing is open.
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
    final text = Theme.of(context).textTheme;
    final c = context.colors;
    final ticketsDone = journey.legsNeedingProof.isEmpty;
    final canPublish = kycVerified && ticketsDone;
    final proofLegs = [
      for (final leg in journey.legs)
        if (leg.proofRequired) leg,
    ];

    return AppScaffold(
      topBar: AppTopBar(title: l.tripPublishChecklistTitle, showBack: true),
      footer: AppButton(
        label: l.journeyPublish,
        isLoading: publishing,
        onPressed: canPublish ? onPublish : null,
      ),
      body: ListView(
        padding: AppScrollPadding.pageWithFooter(context),
        children: [
          Text(
            l.tripPublishChecklistBody,
            style: text.bodyMedium?.copyWith(color: c.textSecondary),
          ),
          const SizedBox(height: AppSpace.lg),
          AppCard(
            padding: const EdgeInsets.all(AppSpace.md),
            child: RouteSummary(
              from: journeyStartLabel(journey),
              to: journeyDestinationLabel(journey),
            ),
          ),
          const SizedBox(height: AppSpace.lg),
          _RequirementRow(
            icon: Icons.check_circle_rounded,
            tone: StatusTone.good,
            title: l.tripPublishTripDetails,
            trailing: StatusPill(
              label: l.tripPublishDone,
              tone: StatusTone.good,
              icon: Icons.check_circle_rounded,
              compact: true,
            ),
          ),
          const SizedBox(height: AppSpace.md),
          if (kycVerified)
            _RequirementRow(
              key: const ValueKey('trip-publish-kyc'),
              icon: Icons.verified_user_rounded,
              tone: StatusTone.good,
              title: l.tripPublishIdentityCheck,
              trailing: StatusPill(
                label: l.tripPublishDone,
                tone: StatusTone.good,
                icon: Icons.check_circle_rounded,
                compact: true,
              ),
            )
          else
            _RequirementRow(
              key: const ValueKey('trip-publish-kyc'),
              icon: Icons.verified_user_outlined,
              tone: StatusTone.action,
              title: l.tripPublishIdentityCheck,
              subtitle: l.kycRequiredForJourney,
              trailing: AppButton(
                label: l.kycStartAction,
                variant: AppButtonVariant.secondary,
                expand: false,
                onPressed: onOpenKyc,
              ),
            ),
          for (final leg in proofLegs) ...[
            const SizedBox(height: AppSpace.md),
            _proofRow(context, l, leg),
          ],
        ],
      ),
    );
  }

  Widget _proofRow(BuildContext context, L l, JourneyLeg leg) {
    final style = legProofStateStyle(l, leg.proofState);
    final approved = leg.proofState == LegProofState.approved;
    return _RequirementRow(
      key: ValueKey('trip-publish-leg-${leg.id}'),
      icon: leg.mode.icon,
      tone: style.tone,
      title: l.proofLegLabel(
        leg.position + 1,
        legOriginLabel(leg),
        legDestinationLabel(leg),
      ),
      subtitle: approved ? null : style.label,
      trailing: approved
          ? StatusPill(
              label: style.label,
              tone: style.tone,
              icon: style.icon,
              compact: true,
            )
          : AppButton(
              label: l.tripPublishTicketAction,
              variant: AppButtonVariant.secondary,
              expand: false,
              onPressed: () => onOpenLegProof(leg),
            ),
    );
  }
}

class _RequirementRow extends StatelessWidget {
  const _RequirementRow({
    required this.icon,
    required this.tone,
    required this.title,
    required this.trailing,
    this.subtitle,
    super.key,
  });

  final IconData icon;
  final StatusTone tone;
  final String title;
  final String? subtitle;
  final Widget trailing;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final c = context.colors;
    return AppCard(
      padding: const EdgeInsets.all(AppSpace.md),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.only(top: AppSpace.xs),
                child: Icon(
                  icon,
                  size: AppIconSize.medium,
                  color: StatusStyle.of(context, tone).accent,
                ),
              ),
              const SizedBox(width: AppSpace.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title, style: text.titleSmall),
                    if (subtitle != null) ...[
                      const SizedBox(height: AppSpace.xs),
                      Text(
                        subtitle!,
                        style: text.bodySmall?.copyWith(color: c.textSecondary),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: AppSpace.sm),
          trailing,
        ],
      ),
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
    final c = context.colors;
    return AppScaffold(
      topBar: AppTopBar(title: l.tripPublishedTitle, showBack: true),
      body: ListView(
        padding: AppScrollPadding.page(context),
        children: [
          AppCard(
            accent: StatusTone.good,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(Icons.check_circle_rounded, size: 36, color: c.success),
                const SizedBox(height: AppSpace.md),
                Text(
                  l.tripPublishedTitle,
                  style: text.titleLarge?.copyWith(fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: AppSpace.sm),
                Text(
                  l.tripPublishedBody,
                  style: text.bodyMedium?.copyWith(color: c.textSecondary),
                ),
                const SizedBox(height: AppSpace.md),
                RouteSummary(
                  from: journeyStartLabel(journey),
                  to: journeyDestinationLabel(journey),
                ),
              ],
            ),
          ),
          const SizedBox(height: AppSpace.lg),
          AppButton(
            label: l.homeFindParcels,
            icon: Icons.search_rounded,
            onPressed: () =>
                context.openBrowseRequests(carryJourneyId: journey.id),
          ),
          const SizedBox(height: AppSpace.md),
          AppButton(
            label: l.tripPublishedManage,
            variant: AppButtonVariant.secondary,
            onPressed: () => context.openJourney(journey.id),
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
