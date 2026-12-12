/// The negotiation on one match.
///
/// ## The rule this screen exists to obey
///
/// **It never decides whose turn it is.** The server publishes
/// `awaiting_party`, `awaiting_user_id` and a per-viewer `allowed_actions` on
/// every offer, and every button here is gated on exactly that. Recomputing
/// the state machine locally is how a client ends up offering "Accept" on an
/// offer the user proposed themselves, or a moment after a race has closed it.
///
/// The consequence is that a stale screen degrades safely: worst case the
/// server refuses, the refusal carries a machine code, and the screen refreshes
/// and explains rather than insisting.
///
/// The sender proposes first in V1. A traveller therefore never opens a
/// negotiation here — only accept, decline, or propose another price in reply
/// to what arrived.
///
/// ## Money (J6.1)
///
/// An offer's reward is its **base** reward; the sender's Boost is added on top.
/// Every total here is a server field that already includes the Boost — this
/// screen never adds the two. Accepting sends the totals the confirmation
/// showed, and the server refuses if they are no longer what would commit.
///
/// ## Live money (J6.2)
///
/// While the offer on screen is pending, its totals are provisional: the sender
/// can still change their Boost. The server then sends
/// `offer.economics_changed`, which carries no amount, and this screen re-reads
/// the offer over HTTP — it never adjusts a figure itself. If the figures it
/// rendered moved, one quiet line says so. A closed or accepted offer does not
/// listen at all. The acceptance refusal above stays the guarantee; this only
/// shortens the time a stale figure is on screen.
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/app_state.dart';
import '../../app/router.dart';
import '../../core/api/api_exception.dart';
import '../../core/api/error_codes.dart';
import '../../core/live/live_updates.dart';
import '../../core/money/money.dart';
import '../../core/session/session.dart';
import '../../data/repositories.dart';
import '../../design/components/feedback.dart';
import '../../design/components/forms.dart';
import '../../design/components/money.dart';
import '../../design/components/navigation.dart';
import '../../design/components/primitives.dart';
import '../../design/components/tracking.dart';
import '../../design/components/route.dart';
import '../../design/components/sheets.dart';
import '../../design/components/status.dart';
import '../../design/layout/app_scaffold.dart';
import '../../design/tokens.dart';
import '../../domain/offer.dart';
import '../../domain/money_perspective.dart';
import '../../l10n/app_localizations.dart';
import '../common/formatters.dart';
import '../common/size_pricing_note.dart';
import '../common/status_copy.dart';
import '../discovery/discovery_actions.dart' show rejectionReasons;
import '../requests/request_labels.dart' show requestWeightLabel;
import 'offer_deadline.dart';

class NegotiationScreen extends ConsumerStatefulWidget {
  const NegotiationScreen({required this.matchId, super.key});

  final int matchId;

  @override
  ConsumerState<NegotiationScreen> createState() => _NegotiationScreenState();
}

class _NegotiationScreenState extends ConsumerState<NegotiationScreen> {
  bool _busy = false;
  bool _acceptPending = false;

  /// The last payment or fit refusal, shown beside the offer it refused.
  ///
  /// It outlives a snackbar because its cause does: the fix may take the
  /// traveler to another screen, and the sender needs the reason while they
  /// decide whether to pick another traveler.
  ({int offerId, ApiException error})? _refusal;

  /// Anchors the notice so it can be scrolled into view when it appears.
  final _refusalKey = GlobalKey();

  /// Held only while the offer on screen is provisional.
  LiveUnsubscribe? _economicsSubscription;

  /// The offer this screen last rendered, and the figures it showed for it.
  ({int offerId, _ShownFigures figures})? _lastShown;

  /// The offer whose figures changed while it was on screen.
  int? _updatedOfferId;

  @override
  void initState() {
    super.initState();
    ref.listenManual<AsyncValue<Match>>(
      matchDetailProvider(widget.matchId),
      (_, next) => _onMatch(next),
      fireImmediately: true,
    );
  }

  @override
  void dispose() {
    _economicsSubscription?.call();
    super.dispose();
  }

  void _onMatch(AsyncValue<Match> next) {
    final match = next.value;
    if (match == null) return;
    final offer = match.latestOffer;
    // `provisional` is the server saying these figures can still move. Nothing
    // else can move them, so nothing else listens.
    _followEconomics(
      offer != null && offer.boostTermsStatus == BoostTermsStatus.provisional,
    );

    final account = ref.read(accountProvider);
    final perspective = account == null
        ? null
        : match.moneyPerspectiveFor(account.id);
    if (offer == null || perspective == null) return;
    // A confirmation hint can clear a refusal without changing the price.
    final agreed = offer.travelerSeenTotal;
    final total = offer.travelerTotal;
    if (_refusal?.error.code == ApiErrorCode.travelerConfirmationRequired &&
        (offer.status != OfferStatus.pending ||
            (agreed != null &&
                total != null &&
                total.compareTo(agreed) >= 0))) {
      setState(() => _refusal = null);
    }
    final figures = _shownFigures(offer, perspective);
    final previous = _lastShown;
    _lastShown = (offerId: offer.id, figures: figures);
    // Same offer, different money: say so. A new offer (a counter) has its
    // own heading and needs no "updated" line.
    if (previous != null &&
        previous.offerId == offer.id &&
        previous.figures != figures &&
        mounted) {
      setState(() => _updatedOfferId = offer.id);
    }
  }

  void _followEconomics(bool follow) {
    if (follow == (_economicsSubscription != null)) return;
    if (!follow) {
      _economicsSubscription!();
      _economicsSubscription = null;
      return;
    }
    _economicsSubscription = ref.read(liveUpdatesProvider).register(
      LiveResource.offerEconomics(widget.matchId),
      () {
        // A hint, not a figure: re-read the offer that owns the numbers.
        if (mounted) ref.invalidate(matchDetailProvider(widget.matchId));
      },
    );
  }

  Future<void> _run(Offer offer, Future<void> Function() action) async {
    setState(() {
      _busy = true;
      _refusal = null;
    });
    try {
      await action();
    } on ApiException catch (error) {
      if (!mounted) return;
      _handleRefusal(offer, error);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// Turns a refusal into what the user sees.
  ///
  /// A payment or fit refusal is persistent: it stays true after a snackbar
  /// would have gone, and its remedy is often a place to go. Every other code
  /// keeps the transient snackbar.
  void _handleRefusal(Offer offer, ApiException error) {
    // A stale-state refusal means this screen's picture of the world moved
    // on. Refreshing is the fix, and the explanation comes from the code.
    if (error.code.impliesStaleClientState) refreshVolatileState(ref);
    // The deadline passed under the user's finger. That is not an error to
    // report: the refresh above shows the expired state and its next step.
    if (error.code == ApiErrorCode.offerExpired) return;
    switch (error.code) {
      case ApiErrorCode.travelerConfirmationRequired ||
          ApiErrorCode.payoutPreferenceRequired ||
          ApiErrorCode.payoutAccountRequired ||
          ApiErrorCode.fundingRouteUnavailable ||
          ApiErrorCode.payoutProfilesDisabled ||
          ApiErrorCode.incompatibleCandidate:
        setState(() => _refusal = (offerId: offer.id, error: error));
        WidgetsBinding.instance.addPostFrameCallback((_) {
          final notice = _refusalKey.currentContext;
          if (notice == null || !mounted) return;
          Scrollable.ensureVisible(
            notice,
            duration: AppMotion.respecting(context, AppMotion.fast),
          );
        });
      default:
        AppSnack.failure(context, error);
    }
  }

  Future<void> _accept(Offer offer) async {
    if (_busy || _acceptPending) return;
    setState(() => _acceptPending = true);
    try {
      final l = L.of(context);
      final locale = Localizations.localeOf(context);
      final account = ref.read(accountProvider);
      final match = ref.read(matchDetailProvider(widget.matchId)).value;
      if (account == null || match == null) return;

      final perspective = match.moneyPerspectiveFor(account.id);
      if (perspective == null) return;
      final amount = offer.amountFor(perspective);
      final isSender = perspective.isSender;
      final confirmed = await confirmAction(
        context,
        title: amount == null
            ? l.offerAccept
            : isSender
            ? l.offerAcceptSenderConfirmTitle(amount.format(locale))
            : l.offerAcceptTravelerConfirmTitle(amount.format(locale)),
        body: isSender ? l.offerAcceptSenderBody : l.offerAcceptTravelerBody,
        confirmLabel: l.offerAccept,
      );
      if (!confirmed || !mounted) return;

      await _run(offer, () async {
        // Exactly the totals on the screen and in the dialog. If the sender
        // changed their Boost in the meantime the server refuses, the screen
        // refreshes, and the user is told the amounts moved.
        final deal = await ref
            .read(matchingRepositoryProvider)
            .accept(
              offer.id,
              shownTravelerTotal: offer.travelerTotal,
              shownSenderTotal: offer.senderTotalWithBoost,
            );
        if (!mounted) return;
        refreshVolatileState(ref);
        // The sender's next step is paying; the traveller's is waiting. Both
        // belong on the deal, so send the sender straight to the payment screen
        // and the traveller to the deal itself.
        if (isSender) {
          context
            ..pop()
            ..openDealPayment(deal.id);
        } else {
          context
            ..pop()
            ..openDeal(deal.id);
        }
      });
    } finally {
      if (mounted) setState(() => _acceptPending = false);
    }
  }

  Future<void> _confirmTotal(Offer offer) async {
    final total = offer.travelerTotal;
    if (_busy || total == null || !offer.canConfirmTotal) return;
    await _run(offer, () async {
      await ref.read(matchingRepositoryProvider).confirmTotal(offer.id, total);
      if (!mounted) return;
      refreshVolatileState(ref);
      ref.invalidate(matchOffersProvider(widget.matchId));
    });
  }

  Future<void> _decline(Offer offer) async {
    final l = L.of(context);
    final account = ref.read(accountProvider);
    final match = ref.read(matchDetailProvider(widget.matchId)).value;
    final perspective = account == null || match == null
        ? null
        : match.moneyPerspectiveFor(account.id);
    // The server records "no more offers" only when the traveler declines the
    // sender's offer; the checkbox means nothing anywhere else.
    final canCloseToParcel =
        perspective != null &&
        perspective.isTraveler &&
        offer.proposedBy == ProposedBy.sender &&
        offer.isV1;
    var noMoreOffers = false;
    final confirmed = await confirmAction(
      context,
      title: l.offerDeclineConfirmTitle,
      body: l.offerDeclineConfirmBody,
      confirmLabel: l.offerDecline,
      isDestructive: true,
      consequence: canCloseToParcel
          ? StatefulBuilder(
              builder: (_, setCheck) => AppCheckTile(
                value: noMoreOffers,
                onChanged: (value) => setCheck(() => noMoreOffers = value),
                title: l.offerNoMoreOffers,
              ),
            )
          : null,
    );
    if (!confirmed || !mounted) return;
    await _run(offer, () async {
      await ref
          .read(matchingRepositoryProvider)
          .decline(offer.id, noMoreOffers: noMoreOffers);
      if (!mounted) return;
      refreshVolatileState(ref);
      ref.invalidate(matchOffersProvider(widget.matchId));
    });
  }

  Future<void> _withdraw(Offer offer) async {
    await _run(offer, () async {
      await ref.read(matchingRepositoryProvider).withdraw(offer.id);
      if (!mounted) return;
      refreshVolatileState(ref);
      ref.invalidate(matchOffersProvider(widget.matchId));
    });
  }

  Future<void> _counter(Offer offer) =>
      _openCounterSheet(offer, raising: false);

  Future<void> _raise(Offer offer) => _openCounterSheet(offer, raising: true);

  Future<void> _openCounterSheet(Offer offer, {required bool raising}) async {
    final account = ref.read(accountProvider);
    final match = ref.read(matchDetailProvider(widget.matchId)).value;
    if (account == null || match == null) return;
    final perspective = match.moneyPerspectiveFor(account.id);
    if (perspective == null) return;

    await showAppSheet<void>(
      context,
      builder: (sheetContext) => _CounterSheet(
        current: offer.travelerReward,
        boost: offer.hasBoost ? offer.boostTravelerBonus : null,
        perspective: perspective,
        raising: raising,
        replacingOwnPrice: offer.canConfirmTotal,
        onSend: (cents) => _sendCounter(
          offer,
          cents,
          raising: raising,
          shownTravelerTotal: perspective.isTraveler
              ? offer.travelerTotal
              : null,
        ),
      ),
    );
  }

  /// Sends a counter or a raise from inside the sheet.
  ///
  /// A refusal the field can fix comes back as its message, so the sheet
  /// stays open on the amount. Anything else is handled on the screen, and
  /// the sheet closes.
  Future<String?> _sendCounter(
    Offer offer,
    int cents, {
    bool raising = false,
    Money? shownTravelerTotal,
  }) async {
    setState(() {
      _busy = true;
      _refusal = null;
    });
    try {
      final repository = ref.read(matchingRepositoryProvider);
      if (raising) {
        await repository.raise(
          offerId: offer.id,
          travelerRewardEurCents: cents,
        );
      } else {
        await repository.counter(
          offerId: offer.id,
          travelerRewardEurCents: cents,
          shownTravelerTotal: shownTravelerTotal,
        );
      }
      if (!mounted) return null;
      refreshVolatileState(ref);
      ref.invalidate(matchOffersProvider(widget.matchId));
      return null;
    } on ApiException catch (error) {
      if (!mounted) return null;
      if (error.code == ApiErrorCode.rewardBelowMinimum) {
        final l = L.of(context);
        final locale = Localizations.localeOf(context);
        final minimum = error.intExtra('minimum_reward_eur_cents');
        return minimum == null
            ? l.staleRewardBelowMinimum
            : l.offerBelowMinimum(Money.eurCents(minimum).format(locale));
      }
      // A raise that no longer beats the waiting offer: correct the amount
      // here with the server's own figure rather than close the sheet.
      if (raising && error.code == ApiErrorCode.offerNotHigher) {
        final l = L.of(context);
        final locale = Localizations.localeOf(context);
        final previous =
            error.intExtra('previous_reward_eur_cents') ??
            offer.travelerReward?.minorUnits;
        return previous == null
            ? l.staleTryAgain
            : l.offerMoreThan(Money.eurCents(previous).format(locale));
      }
      _handleRefusal(offer, error);
      return null;
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = L.of(context);
    final account = ref.watch(accountProvider);
    final match = ref.watch(matchDetailProvider(widget.matchId));
    final offers = ref.watch(matchOffersProvider(widget.matchId));

    return AppScaffold(
      topBar: AppTopBar(title: l.offerHistoryTitle, showBack: true),
      body: AsyncView<Match>(
        value: match,
        onRetry: () => ref.invalidate(matchDetailProvider(widget.matchId)),
        loading: () => const Padding(
          padding: EdgeInsets.all(AppSpace.gutter),
          child: SkeletonDetail(),
        ),
        data: (data) {
          if (account == null) return const SkeletonDetail();
          final perspective = data.moneyPerspectiveFor(account.id);
          if (perspective == null) return const SizedBox.shrink();
          final current = data.latestOffer;

          return RefreshIndicator(
            onRefresh: () async {
              ref
                ..invalidate(matchDetailProvider(widget.matchId))
                ..invalidate(matchOffersProvider(widget.matchId));
            },
            child: ListView(
              padding: AppScrollPadding.pageWithFooter(context),
              children: [
                _Header(match: data, viewerId: account.id),
                const SizedBox(height: AppSpace.xl),

                if (current == null)
                  AppEmptyState(
                    title: l.offerEmptyTitle,
                    body: l.offerEmptyBody,
                    icon: Icons.local_offer_outlined,
                    compact: true,
                  )
                else ...[
                  if (_refusal case final refusal?
                      when refusal.offerId == current.id) ...[
                    _RefusalNotice(
                      key: _refusalKey,
                      error: refusal.error,
                      perspective: perspective,
                    ),
                    const SizedBox(height: AppSpace.xl),
                  ],
                  _CurrentOffer(
                    offer: current,
                    viewerId: account.id,
                    perspective: perspective,
                    updated: _updatedOfferId == current.id,
                    onDeadlinePassed: () => refreshVolatileState(ref),
                  ),
                  const SizedBox(height: AppSpace.xl),
                ],

                _History(
                  matchId: widget.matchId,
                  offers: offers,
                  perspective: perspective,
                ),
              ],
            ),
          );
        },
      ),
      footer: _Actions(
        matchId: widget.matchId,
        busy: _busy,
        disabled: _busy || _acceptPending,
        onAccept: _accept,
        onConfirmTotal: _confirmTotal,
        awaitingConfirmationId:
            _refusal?.error.code == ApiErrorCode.travelerConfirmationRequired
            ? _refusal?.offerId
            : null,
        onCounter: _counter,
        onDecline: _decline,
        onWithdraw: _withdraw,
        onRaise: _raise,
      ),
    );
  }
}

class _Header extends StatelessWidget {
  const _Header({required this.match, required this.viewerId});

  final Match match;
  final int viewerId;

  @override
  Widget build(BuildContext context) {
    final l = L.of(context);
    final c = context.colors;
    final text = Theme.of(context).textTheme;
    final parcel = match.parcel;
    final weight = parcel == null
        ? ''
        : requestWeightLabel(context, parcel.actualWeightKg, parcel.category);
    final dimensions = parcel == null
        ? ''
        : formatDimensions(
            context,
            parcel.lengthCm,
            parcel.widthCm,
            parcel.heightCm,
          );
    // One line for what is being carried: the weight label it always showed,
    // plus the size when the parcel has one. Documents keep saying
    // "Documents" and carry no size.
    final sizeLine = [
      if (weight.isNotEmpty) weight,
      if (dimensions.isNotEmpty) dimensions,
    ].join(' · ');
    final termsPricing = match.latestOffer?.termsPricing;

    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              AppAvatar(
                initials: initialsFor(match.counterpartyName(viewerId)),
                name: match.counterpartyName(viewerId),
                photo: match.counterpartyPhoto(viewerId),
              ),
              const SizedBox(width: AppSpace.md),
              Expanded(
                child: Text(
                  match.counterpartyName(viewerId),
                  style: text.titleSmall,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
          if (match.trackingNumber != null) ...[
            const SizedBox(height: AppSpace.lg),
            TrackingNumberView(number: match.trackingNumber),
          ],
          if (parcel?.origin != null && parcel?.destination != null) ...[
            const SizedBox(height: AppSpace.lg),
            // Coarse labels only: locations stay city-level until the deal is
            // funded, and this screen is by definition before that.
            RouteSummary(
              from: parcel!.origin!.coarseLabel,
              to: parcel.destination!.coarseLabel,
            ),
          ],
          if (parcel != null && parcel.title.isNotEmpty) ...[
            const SizedBox(height: AppSpace.md),
            Text(parcel.title, style: text.titleSmall),
          ],
          if (sizeLine.isNotEmpty) ...[
            SizedBox(
              height: parcel != null && parcel.title.isNotEmpty
                  ? AppSpace.xs
                  : AppSpace.md,
            ),
            Text(
              sizeLine,
              style: text.bodySmall?.copyWith(color: c.textSecondary),
            ),
          ],
          if (parcel != null && parcel.fragile) ...[
            const SizedBox(height: AppSpace.sm),
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: StatusPill(
                label: l.requestFragile,
                tone: StatusTone.waiting,
                icon: Icons.warning_amber_rounded,
              ),
            ),
          ],
          if (parcel != null && parcel.handlingNotes.isNotEmpty)
            DetailRow(
              label: l.requestNoteLabel,
              value: Text(parcel.handlingNotes),
            ),
          if (termsPricing != null && termsPricing.isPricedBySize) ...[
            const SizedBox(height: AppSpace.sm),
            SizePricingNote(
              chargeableKg: termsPricing.chargeableWeightKg,
              actualKg: termsPricing.actualWeightKg,
            ),
          ],
          if (match.matchedDistanceBand != null) ...[
            const SizedBox(height: AppSpace.xs),
            Text(
              formatDistanceBand(context, match.matchedDistanceBand),
              style: text.bodySmall?.copyWith(color: c.textTertiary),
            ),
          ],
        ],
      ),
    );
  }
}

/// The money a viewer is actually shown for one offer, in minor units.
///
/// Compared, never computed: it is how the screen notices that a re-read
/// changed what it had on display. A record, so equality is by value. The
/// sender-only figures are left out for a Traveler, who is not told the offer
/// updated because a number they never see moved.
typedef _ShownFigures = (int?, int?, int?, int?);

_ShownFigures _shownFigures(Offer offer, MoneyPerspective perspective) => (
  offer.travelerTotal?.minorUnits,
  offer.boostTravelerBonus?.minorUnits,
  perspective.isSender ? offer.boostPlatformFee?.minorUnits : null,
  perspective.isSender ? offer.senderTotalWithBoost?.minorUnits : null,
);

class _CurrentOffer extends StatelessWidget {
  const _CurrentOffer({
    required this.offer,
    required this.viewerId,
    required this.perspective,
    required this.onDeadlinePassed,
    this.updated = false,
  });

  final Offer offer;
  final int viewerId;
  final MoneyPerspective perspective;

  /// The countdown reached zero while this offer was on screen.
  final VoidCallback onDeadlinePassed;

  /// The figures changed while this offer was on screen.
  final bool updated;

  @override
  Widget build(BuildContext context) {
    final l = L.of(context);
    final locale = Localizations.localeOf(context);
    final c = context.colors;
    final reward = offer.travelerReward;
    final fee = offer.platformFee;
    final isSender = perspective.isSender;
    final travelerTotal = offer.travelerTotal;
    final senderTotal = offer.senderTotalWithBoost;
    final boost = offer.boostTravelerBonus;
    final hasBoost = offer.hasBoost;
    // A pending offer's Boost is still the sender's to change. Say so, once,
    // rather than let a figure move without explanation.
    final provisionalBoostNote =
        hasBoost &&
            !offer.canConfirmTotal &&
            offer.boostTermsStatus == BoostTermsStatus.provisional
        ? (isSender
              ? l.offerBoostIncludedSender(boost!.format(locale))
              : l.offerBoostIncludedTraveler(boost!.format(locale)))
        : null;

    final mine = offer.wasProposedBy(viewerId);
    final heading = mine && offer.parentOfferId != null
        ? l.offerYourCounterTitle
        : switch ((perspective, mine)) {
            (MoneyPerspective.sender, true) => l.offerYourOfferTitle,
            (MoneyPerspective.sender, false) => l.offerTravelerCounterTitle,
            (MoneyPerspective.traveler, true) => l.offerYourCounterTitle,
            (MoneyPerspective.traveler, false) => l.offerSenderOfferTitle,
          };

    final awaitingLabel = switch (offer.awaitingParty) {
      OfferParty.sender =>
        offer.isAwaiting(viewerId) ? l.offerAwaitingYou : l.offerAwaitingSender,
      OfferParty.traveler =>
        offer.isAwaiting(viewerId)
            ? l.offerAwaitingYou
            : l.offerAwaitingTraveler,
      OfferParty.unknown => offerStatusCopy(context, offer.status).label,
    };

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // A Wrap, not a Row: "En attente du voyageur" beside "Votre offre" does
        // not fit a 320 px phone at larger text sizes, and a fixed-width pill
        // next to an Expanded title crushes the title to nothing. When both
        // fit they sit at opposite ends exactly as before; when they do not,
        // the pill takes its own line instead of truncating either. Full width,
        // or a Wrap in a start-aligned Column shrinks to its children and
        // there is no space to put between them.
        SizedBox(
          width: double.infinity,
          child: Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: AppSpace.sm,
            runSpacing: AppSpace.xs,
            children: [
              Text(heading, style: Theme.of(context).textTheme.titleSmall),
              StatusPill(
                label: awaitingLabel,
                tone: offer.isAwaiting(viewerId)
                    ? StatusTone.action
                    : offerStatusCopy(context, offer.status).tone,
                icon: offer.isAwaiting(viewerId)
                    ? Icons.reply_rounded
                    : offerStatusCopy(context, offer.status).icon,
                compact: true,
              ),
            ],
          ),
        ),
        // The expired state below says it in full; a line for the deadline
        // would say it twice.
        if (offer.status != OfferStatus.expired) ...[
          const SizedBox(height: AppSpace.md),
          OfferDeadline(
            offer: offer,
            viewerId: viewerId,
            onElapsed: onDeadlinePassed,
          ),
        ],
        const SizedBox(height: AppSpace.lg),

        // The designed end of a proposal nobody answered in time. The next
        // step is on the action bar below.
        if (offer.status == OfferStatus.expired) ...[
          InfoNotice(
            title: l.offerExpiredTitle,
            message: isSender
                ? l.offerExpiredBodySender
                : l.offerExpiredBodyTraveler,
            tone: StatusTone.neutral,
            icon: Icons.timer_off_rounded,
          ),
          const SizedBox(height: AppSpace.md),
        ],

        // Quiet, in place, and announced: the values below already are the new
        // ones. No dialog, no navigation, nothing accepted on anyone's behalf.
        if (updated) ...[
          InfoNotice(
            message: l.offerEconomicsUpdated,
            tone: StatusTone.progress,
            icon: Icons.update_rounded,
          ),
          const SizedBox(height: AppSpace.md),
        ],

        // Every figure is a server field. The sender gets the payment build-up;
        // the traveller gets the one amount they earn and no checkout framing.
        // Both read the same lines, in the same order, as the Deal screen.
        if (isSender)
          MoneyBreakdown(
            title: l.moneyBreakdownTitle,
            explainer: l.moneyRewardNotReduced,
            lines: offer.hasTotals
                ? [
                    if (hasBoost) ...[
                      if (reward != null)
                        MoneyLine(label: l.moneyBaseReward, amount: reward),
                      MoneyLine(label: l.moneyBoostBonus, amount: boost!),
                      MoneyLine.total(
                        label: l.moneyTravelerReceives,
                        amount: travelerTotal!,
                      ),
                    ] else
                      MoneyLine(
                        label: l.moneyTravelerReceives,
                        amount: travelerTotal!,
                      ),
                    if (fee != null)
                      MoneyLine(label: l.moneyPlatformFee, amount: fee),
                    if (offer.boostPlatformFee?.isPositive ?? false)
                      MoneyLine(
                        label: l.moneyBoostFee,
                        amount: offer.boostPlatformFee!,
                      ),
                    MoneyLine.total(label: l.moneyYouPay, amount: senderTotal!),
                  ]
                // No total was published — a closed or legacy offer. What is
                // left is the base economics, named as base.
                : [
                    if (reward != null)
                      MoneyLine(label: l.moneyBaseReward, amount: reward),
                    if (fee != null)
                      MoneyLine(label: l.moneyPlatformFee, amount: fee),
                    if (offer.senderTotal != null)
                      MoneyLine.total(
                        label: l.moneyTotalExcludingBoost,
                        amount: offer.senderTotal!,
                      ),
                  ],
          )
        else if (travelerTotal != null) ...[
          // The dominant number is what the traveller is actually paid.
          AppCard(
            child: MoneyHero(amount: travelerTotal, label: l.moneyYouReceive),
          ),
          if (hasBoost && reward != null) ...[
            const SizedBox(height: AppSpace.md),
            MoneyBreakdown(
              lines: [
                MoneyLine(label: l.moneyBaseReward, amount: reward),
                MoneyLine(label: l.moneyBoostBonus, amount: boost!),
              ],
            ),
          ],
        ] else if (reward != null)
          AppCard(
            child: MoneyHero(amount: reward, label: l.moneyBaseReward),
          ),

        if (provisionalBoostNote != null) ...[
          const SizedBox(height: AppSpace.sm),
          Text(
            provisionalBoostNote,
            style: Theme.of(
              context,
            ).textTheme.bodySmall?.copyWith(color: c.textSecondary),
          ),
        ],

        if (offer.note.isNotEmpty) ...[
          const SizedBox(height: AppSpace.lg),
          AppInsetGroup(
            child: Text(
              offer.note,
              style: Theme.of(context).textTheme.bodyMedium,
            ),
          ),
        ],
      ],
    );
  }
}

/// Why an accept or a counter was refused, kept beside the offer it refused.
///
/// A payment or fit refusal is a condition, not a failed tap: the traveler's
/// payout setup is missing, the sender's deposit cannot fund this rail, or
/// the parcel and trip stopped fitting. The traveler is sent to the fix; the
/// sender is told what changed and what their choices are.
class _RefusalNotice extends StatelessWidget {
  const _RefusalNotice({
    required this.error,
    required this.perspective,
    super.key,
  });

  final ApiException error;
  final MoneyPerspective perspective;

  @override
  Widget build(BuildContext context) {
    final l = L.of(context);
    final isSender = perspective.isSender;
    var title = l.offerCannotAcceptTitle;
    var tone = StatusTone.waiting;
    var icon = Icons.info_outline_rounded;
    String? actionLabel;
    VoidCallback? onAction;
    final String message;

    switch (error.code) {
      case ApiErrorCode.travelerConfirmationRequired:
        message = l.offerTravelerMustConfirm;
      case ApiErrorCode.payoutPreferenceRequired when isSender:
        message = l.offerPayoutCurrencySender;
      case ApiErrorCode.payoutPreferenceRequired:
        title = l.offerPayoutCurrencyTitle;
        message = l.offerPayoutCurrencyTraveler;
        tone = StatusTone.action;
        icon = Icons.account_balance_wallet_outlined;
        actionLabel = l.offerChoosePayoutCurrency;
        onAction = () => context.openPayoutMethods();
      case ApiErrorCode.payoutAccountRequired when isSender:
        title = l.offerPayoutAccountSenderTitle;
        message = l.offerPayoutAccountSender;
      case ApiErrorCode.payoutAccountRequired:
        title = l.offerPayoutAccountTitle;
        message = l.offerPayoutAccountTraveler;
        tone = StatusTone.action;
        icon = Icons.account_balance_wallet_outlined;
        actionLabel = l.payoutActionSetupEur;
        onAction = () => context.openPayoutMethods();
      case ApiErrorCode.fundingRouteUnavailable when isSender:
        title = l.offerFundingUnavailableSenderTitle;
        message = l.offerFundingUnavailableSender;
      case ApiErrorCode.fundingRouteUnavailable:
        message = l.offerDepositRouteTraveler;
        icon = Icons.account_balance_wallet_outlined;
        actionLabel = l.payoutMethodsTitle;
        onAction = () => context.openPayoutMethods();
      case ApiErrorCode.payoutProfilesDisabled:
        message = l.offerPaymentsPaused;
      default:
        title = l.staleTitle;
        message = _doesNotFitMessage(l);
    }

    return InfoNotice(
      title: title,
      message: message,
      tone: tone,
      icon: icon,
      actionLabel: actionLabel,
      onAction: onAction,
    );
  }

  /// The server's reasons, listed as `sendCarrySignal` lists them, or the
  /// plain line when it sent none.
  String _doesNotFitMessage(L l) {
    final reasons = rejectionReasons(
      l,
      error.stringListExtra('rejection_codes'),
    );
    return reasons.isEmpty
        ? l.offerNoLongerFits
        : '${l.carryIncompatible}\n${reasons.map((r) => '• $r').join('\n')}';
  }
}

class _History extends ConsumerWidget {
  const _History({
    required this.matchId,
    required this.offers,
    required this.perspective,
  });

  final int matchId;
  final AsyncValue<List<Offer>> offers;
  final MoneyPerspective perspective;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = L.of(context);
    final c = context.colors;
    final locale = Localizations.localeOf(context);
    final account = ref.watch(accountProvider);

    return AsyncView<List<Offer>>(
      value: offers,
      onRetry: () => ref.invalidate(matchOffersProvider(matchId)),
      loading: SizedBox.shrink,
      error: (error) => InlineFailure(
        error: error,
        onRetry: () => ref.invalidate(matchOffersProvider(matchId)),
      ),
      data: (all) {
        // The newest offer is already shown in full above.
        final past = all.skip(1).toList(growable: false);
        if (past.isEmpty || account == null) return const SizedBox.shrink();

        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SectionHeader(title: l.offerHistoryTitle),
            for (final offer in past)
              Padding(
                padding: const EdgeInsets.only(bottom: AppSpace.md),
                child: Row(
                  children: [
                    StatusDot(
                      tone: offerStatusCopy(context, offer.status).tone,
                    ),
                    const SizedBox(width: AppSpace.md),
                    Expanded(
                      child: Text(
                        _historyLabel(
                          l,
                          offer,
                          perspective: perspective,
                          viewerId: account.id,
                          locale: locale,
                        ),
                        style: Theme.of(
                          context,
                        ).textTheme.bodySmall?.copyWith(color: c.textSecondary),
                      ),
                    ),
                    Text(
                      offerStatusCopy(context, offer.status).label,
                      style: Theme.of(
                        context,
                      ).textTheme.labelSmall?.copyWith(color: c.textTertiary),
                    ),
                  ],
                ),
              ),
          ],
        );
      },
    );
  }

  static String _historyLabel(
    L l,
    Offer offer, {
    required MoneyPerspective perspective,
    required int viewerId,
    required Locale locale,
  }) {
    final mine = offer.wasProposedBy(viewerId);
    final title = perspective.isSender
        ? (mine ? l.offerYourOfferTitle : l.offerTravelerCounterTitle)
        : (mine ? l.offerYourCounterTitle : l.offerSenderOfferTitle);

    // A past offer was countered, declined, withdrawn or expired, so the server
    // publishes no Boost-inclusive total for it — the Boost at the time was
    // never recorded on it. Its reward is then shown as what it is: the base.
    // Rendering it as "you would receive" is the understatement J6.1 removed.
    final total = perspective.isSender
        ? (mine ? offer.senderTotalWithBoost : offer.travelerTotal)
        : offer.travelerTotal;
    if (total == null) {
      final base = offer.travelerReward;
      return base == null
          ? title
          : l.offerHistoryBaseReward(title, base.format(locale));
    }
    if (perspective.isSender) {
      return mine
          ? l.offerYouWouldPay(total.format(locale))
          : l.offerTravelerAsks(total.format(locale));
    }
    return mine
        ? l.offerYouWouldReceive(total.format(locale))
        : l.offerSenderOffers(total.format(locale));
  }
}

/// The action bar.
///
/// Rendered entirely from `allowed_actions`. If the server sends nothing, this
/// shows nothing — which is the correct answer for a closed negotiation.
class _Actions extends ConsumerWidget {
  const _Actions({
    required this.matchId,
    required this.busy,
    required this.disabled,
    required this.onAccept,
    required this.onConfirmTotal,
    required this.awaitingConfirmationId,
    required this.onCounter,
    required this.onDecline,
    required this.onWithdraw,
    required this.onRaise,
  });

  final int matchId;
  final bool busy;
  final bool disabled;
  final Future<void> Function(Offer) onAccept;
  final Future<void> Function(Offer) onConfirmTotal;
  final int? awaitingConfirmationId;
  final Future<void> Function(Offer) onCounter;
  final Future<void> Function(Offer) onDecline;
  final Future<void> Function(Offer) onWithdraw;
  final Future<void> Function(Offer) onRaise;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = L.of(context);
    final match = ref.watch(matchDetailProvider(matchId)).value;
    final offer = match?.latestOffer;
    if (offer != null && offer.status == OfferStatus.expired) {
      return _ExpiredNextStep(parcelId: match!.parcelId, matchId: matchId);
    }
    if (offer == null || !offer.hasAnyAction) return const SizedBox.shrink();

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (offer.travelerTotal case final total?
            when offer.canConfirmTotal) ...[
          InfoNotice(
            message: l.offerLoweredBoost(
              total.format(Localizations.localeOf(context)),
            ),
            icon: Icons.price_change_outlined,
            tone: StatusTone.action,
          ),
          const SizedBox(height: AppSpace.sm),
          AppButton(
            label: l.actionConfirm,
            isLoading: busy,
            onPressed: disabled ? null : () => onConfirmTotal(offer),
          ),
        ],
        if (offer.canAccept)
          AppButton(
            label: l.offerAccept,
            isLoading: busy,
            onPressed: disabled || awaitingConfirmationId == offer.id
                ? null
                : () => onAccept(offer),
          ),
        if (offer.canCounter) ...[
          if (offer.canAccept || offer.canConfirmTotal)
            const SizedBox(height: AppSpace.sm),
          AppButton(
            label: l.offerProposeAnotherPrice,
            variant: AppButtonVariant.secondary,
            onPressed: disabled ? null : () => onCounter(offer),
          ),
        ],
        if (offer.canDecline) ...[
          const SizedBox(height: AppSpace.sm),
          AppButton(
            label: l.offerDecline,
            variant: AppButtonVariant.tertiary,
            onPressed: disabled ? null : () => onDecline(offer),
          ),
        ],
        if (offer.canRaise) ...[
          const SizedBox(height: AppSpace.sm),
          AppButton(
            label: l.offerRaise,
            variant: AppButtonVariant.secondary,
            onPressed: disabled ? null : () => onRaise(offer),
          ),
        ],
        if (offer.canWithdraw) ...[
          if (offer.canRaise || offer.canCounter)
            const SizedBox(height: AppSpace.sm),
          AppButton(
            label: l.offerWithdraw,
            variant: AppButtonVariant.tertiary,
            onPressed: disabled ? null : () => onWithdraw(offer),
          ),
        ],
      ],
    );
  }
}

/// What to do after a proposal expired. Not an action on the proposal: it is
/// over, and nothing was reserved. The sender goes back to the travelers for
/// their parcel (the same one may be proposed to again); the traveler to the
/// parcels that are open.
class _ExpiredNextStep extends ConsumerWidget {
  const _ExpiredNextStep({required this.parcelId, required this.matchId});

  final int parcelId;
  final int matchId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = L.of(context);
    final account = ref.watch(accountProvider);
    final match = ref.watch(matchDetailProvider(matchId)).value;
    final perspective = account == null
        ? null
        : match?.moneyPerspectiveFor(account.id);
    if (perspective == null) return const SizedBox.shrink();
    return perspective.isSender
        ? AppButton(
            label: l.offerExpiredActionSender,
            icon: Icons.person_search_outlined,
            onPressed: () => context.openDiscovery(parcelId),
          )
        : AppButton(
            label: l.offerExpiredActionTraveler,
            icon: Icons.inventory_2_outlined,
            onPressed: context.openBrowseRequests,
          );
  }
}

/// Enter a different price, or raise the sender's own waiting one.
///
/// Shows the current figure for reference. The minimum is still the server's
/// to enforce, but a `reward_below_minimum` refusal now comes back into this
/// field so the amount is corrected here rather than in a snackbar over a
/// closed sheet. In raise mode the same happens for `offer_not_higher`: only a
/// strictly higher amount replaces the waiting offer, and the traveler is told
/// once.
///
/// The amount entered is always the **base** reward. With a Boost on the
/// request, the field says so and names the Boost that is added on top, so
/// nobody counters "€40" believing it is the whole payment.
class _CounterSheet extends StatefulWidget {
  const _CounterSheet({
    required this.perspective,
    required this.onSend,
    this.current,
    this.boost,
    this.raising = false,
    this.replacingOwnPrice = false,
  });

  final MoneyPerspective perspective;
  final Money? current;

  /// The Boost the Traveler receives on top, when there is one.
  final Money? boost;

  /// The sender replaces their own waiting offer instead of answering one.
  final bool raising;
  final bool replacingOwnPrice;

  /// Sends the amount. A returned message is shown under the field and the
  /// sheet stays open; null closes it.
  final Future<String?> Function(int cents) onSend;

  @override
  State<_CounterSheet> createState() => _CounterSheetState();
}

class _CounterSheetState extends State<_CounterSheet> {
  late final TextEditingController _amount = TextEditingController(
    // A raise opens empty: the sheet names the waiting offer and the sender
    // types the price. A counter starts from the current amount.
    text: widget.raising ? '' : widget.current?.editableString ?? '',
  );

  String? _error;
  bool _sending = false;

  @override
  void dispose() {
    _amount.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_sending) return;
    final l = L.of(context);
    final locale = Localizations.localeOf(context);
    final cents = AppAmountField.centsOf(_amount);
    if (cents == null || cents <= 0) {
      setState(
        () => _error = cents == null
            ? AppAmountField.hasExcessPrecision(_amount)
                  ? l.validationMoneyPrecision
                  : l.validationNumberInvalid
            : l.validationMustBePositive,
      );
      return;
    }
    // The server refuses a raise that does not beat the waiting offer; this
    // says the same thing without a round trip.
    final current = widget.current;
    if (widget.replacingOwnPrice && cents == current?.minorUnits) {
      setState(() => _error = l.offerChooseDifferentPrice);
      return;
    }
    if (widget.raising && current != null && cents <= current.minorUnits) {
      setState(() => _error = l.offerMoreThan(current.format(locale)));
      return;
    }
    setState(() {
      _sending = true;
      _error = null;
    });
    final refusal = await widget.onSend(cents);
    if (!mounted) return;
    if (refusal == null) {
      Navigator.of(context).pop();
      return;
    }
    setState(() {
      _sending = false;
      _error = refusal;
    });
  }

  @override
  Widget build(BuildContext context) {
    final l = L.of(context);
    final locale = Localizations.localeOf(context);
    final boost = widget.boost;
    final current = widget.current;
    return AppSheet(
      title: widget.raising ? l.offerRaiseTitle : l.offerProposeAnotherPrice,
      subtitle: widget.raising
          ? current == null
                ? null
                : l.offerRaiseExplainer(current.format(locale))
          : widget.perspective.isTraveler
          ? l.offerCounterTravelerExplainer
          : l.offerProposeExplainer,
      footer: AppButton(
        label: widget.raising ? l.offerSendHigher : l.offerSendCounter,
        isLoading: _sending,
        onPressed: _sending ? null : _submit,
      ),
      child: AppAmountField(
        label: boost != null
            ? l.offerBaseRewardLabel
            : widget.perspective.isTraveler
            ? l.moneyYouReceive
            : l.offerRewardLabel,
        helper: boost == null
            ? null
            : widget.perspective.isTraveler
            ? l.offerSenderBoostAddedOnTop(boost.format(locale))
            : l.offerBoostAddedOnTop(boost.format(locale)),
        controller: _amount,
        errorText: _error,
        onChanged: (_) {
          if (_error != null) setState(() => _error = null);
        },
      ),
    );
  }
}
