/// A fixed-price request to carry, on one match.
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
/// The sender asks a traveler to carry the parcel at the fixed price already
/// paid. The traveler accepts or declines; there is no counter-offer.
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
import '../../core/format/locale_formats.dart';
import '../../core/live/live_updates.dart';
import '../../core/session/session.dart';
import '../../data/repositories.dart';
import '../../design/components/feedback.dart';
import '../../design/components/money.dart';
import '../../design/components/navigation.dart';
import '../../design/components/primitives.dart';
import '../../design/components/sheets.dart';
import '../../design/components/status.dart';
import '../../design/layout/app_scaffold.dart';
import '../../design/tokens.dart';
import '../../domain/delivery_request.dart' show ItemCategory;
import '../../domain/money_perspective.dart';
import '../../domain/offer.dart';
import '../../l10n/app_localizations.dart';
import '../common/formatters.dart';
import '../common/next_step.dart' show Perspective;
import '../common/parcel_context.dart';
import '../common/size_pricing_note.dart';
import '../common/status_copy.dart';
import '../discovery/discovery_actions.dart' show rejectionReasons;
import '../requests/request_labels.dart'
    show itemCategoryLabel, matchProductLineLabel, requestWeightLabel;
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
  /// traveler to another screen, and the reason stays while they fix it.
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
    // Same offer, different money: say so. A new request has its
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
          ApiErrorCode.paymentCurrencyNotAccepted ||
          ApiErrorCode.fundingRouteUnavailable ||
          ApiErrorCode.payoutProfilesDisabled ||
          ApiErrorCode.travelerKycNotApproved ||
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

  /// Sends the traveler to fix an acceptance prerequisite and back to this
  /// same offer, which re-reads the server when they return.
  Future<void> _openFix(Future<void> Function() open) async {
    await open();
    if (!mounted) return;
    setState(() => _refusal = null);
    ref.invalidate(matchDetailProvider(widget.matchId));
  }

  Future<void> _accept(Offer offer) async {
    if (_busy || _acceptPending) return;
    setState(() => _acceptPending = true);
    try {
      final l = L.of(context);
      final locale = Localizations.localeOf(context);
      final total = offer.travelerTotal;
      final confirmed = await confirmAction(
        context,
        title: total == null
            ? l.offerAccept
            : l.offerAcceptTravelerConfirmTitle(total.format(locale)),
        body: l.offerAcceptTravelerBody,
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
        context
          ..pop()
          ..openDeal(deal.id);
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
    });
  }

  Future<void> _decline(Offer offer) async {
    final l = L.of(context);
    final confirmed = await confirmAction(
      context,
      title: l.offerDeclineConfirmTitle,
      body: l.offerDeclineConfirmBody,
      confirmLabel: l.offerDecline,
      isDestructive: true,
    );
    if (!confirmed || !mounted) return;
    await _run(offer, () async {
      await ref.read(matchingRepositoryProvider).decline(offer.id);
      if (!mounted) return;
      refreshVolatileState(ref);
    });
  }

  Future<void> _withdraw(Offer offer) async {
    await _run(offer, () async {
      await ref.read(matchingRepositoryProvider).withdraw(offer.id);
      if (!mounted) return;
      refreshVolatileState(ref);
    });
  }

  @override
  Widget build(BuildContext context) {
    final l = L.of(context);
    final account = ref.watch(accountProvider);
    final match = ref.watch(matchDetailProvider(widget.matchId));
    final loadedPerspective = account == null
        ? null
        : match.value?.moneyPerspectiveFor(account.id);
    final title = (loadedPerspective?.isSender ?? false)
        ? l.offerSenderTitle
        : l.offerProposeTitle;

    return AppScaffold(
      topBar: AppTopBar(title: title, showBack: true),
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
          final isSender = perspective.isSender;
          final counterpartyName = data.counterpartyName(account.id);

          return RefreshIndicator(
            onRefresh: () async {
              ref.invalidate(matchDetailProvider(widget.matchId));
            },
            child: ListView(
              padding: AppScrollPadding.pageWithFooter(context),
              children: [
                _contextHeader(
                  context,
                  l,
                  data,
                  account.id,
                  perspective: isSender
                      ? Perspective.sending
                      : Perspective.carrying,
                ),
                _ParcelDetails(match: data),
                const SizedBox(height: AppSpace.md),
                _CounterpartyRow(match: data, viewerId: account.id),
                const SizedBox(height: AppSpace.lg),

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
                      onOpenPayout: () =>
                          _openFix(() => context.openPayoutMethods()),
                      onOpenKyc: () => _openFix(context.openKyc),
                    ),
                    const SizedBox(height: AppSpace.lg),
                  ],
                  _DecisionCard(
                    offer: current,
                    viewerId: account.id,
                    perspective: perspective,
                    counterpartyName: counterpartyName,
                    updated: _updatedOfferId == current.id,
                    onDeadlinePassed: () => refreshVolatileState(ref),
                  ),
                  const SizedBox(height: AppSpace.lg),
                  _OfferHistory(offer: current),
                ],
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
        onDecline: _decline,
        onWithdraw: _withdraw,
      ),
    );
  }

  Widget _contextHeader(
    BuildContext context,
    L l,
    Match match,
    int viewerId, {
    required Perspective perspective,
  }) {
    final parcel = match.parcel;
    final category = parcel?.category ?? ItemCategory.unknown;
    final title = parcel == null
        ? l.parcelFallbackName
        : parcel.title.trim().isNotEmpty
        ? parcel.title.trim()
        : itemCategoryLabel(l, category);
    return ParcelContextHeader(
      compact: true,
      perspective: perspective,
      title: title,
      category: category,
      fromLabel: parcel?.origin?.coarseLabel,
      toLabel: parcel?.destination?.coarseLabel,
      weightKg: parcel?.actualWeightKg,
      counterpartyName: match.counterpartyName(viewerId),
      trackingNumber: match.trackingNumber,
    );
  }
}

/// The parcel's weight, size, fragility, handling note and product lines, as
/// the sender wrote them. Kept below the context header so the traveler sees
/// what they carry.
class _ParcelDetails extends ConsumerWidget {
  const _ParcelDetails({required this.match});

  final Match match;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = L.of(context);
    final c = context.colors;
    final text = Theme.of(context).textTheme;
    final parcel = match.parcel;
    if (parcel == null) return const SizedBox.shrink();
    final products = parcel.products;
    // Only a parcel with product lines needs the catalogue's current labels;
    // a legacy summary keeps no extra request.
    final categories = products.isEmpty
        ? null
        : ref.watch(parcelCategoriesProvider(null)).value;
    final weight = requestWeightLabel(
      context,
      parcel.actualWeightKg,
      parcel.category,
    );
    final dimensions = formatDimensions(
      context,
      parcel.lengthCm,
      parcel.widthCm,
      parcel.heightCm,
    );
    // The weight already sits in the context header; only add a line here
    // when it brings the dimensions too.
    final sizeLine = dimensions.isEmpty
        ? ''
        : [if (weight.isNotEmpty) weight, dimensions].join(' · ');
    final termsPricing = match.latestOffer?.termsPricing;
    final sizePriced = termsPricing?.isPricedBySize ?? false;
    final hasDetails =
        sizeLine.isNotEmpty ||
        parcel.fragile ||
        parcel.handlingNotes.isNotEmpty ||
        products.isNotEmpty ||
        sizePriced ||
        match.matchedDistanceBand != null;
    if (!hasDetails) return const SizedBox.shrink();
    final locale = Localizations.localeOf(context);

    return Padding(
      padding: const EdgeInsets.only(top: AppSpace.sm),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (sizeLine.isNotEmpty)
            Text(
              sizeLine,
              style: text.bodySmall?.copyWith(color: c.textSecondary),
            ),
          if (parcel.fragile) ...[
            const SizedBox(height: AppSpace.sm),
            StatusPill(
              label: l.requestFragile,
              tone: StatusTone.waiting,
              icon: Icons.warning_amber_rounded,
              compact: true,
            ),
          ],
          if (parcel.handlingNotes.isNotEmpty) ...[
            const SizedBox(height: AppSpace.sm),
            DetailRow(
              label: l.requestNoteLabel,
              value: Text(parcel.handlingNotes),
            ),
          ],
          if (products.isNotEmpty) ...[
            const SizedBox(height: AppSpace.md),
            Text(
              l.parcelProducts,
              style: text.titleSmall?.copyWith(fontWeight: FontWeight.w700),
            ),
            for (final product in products)
              _MatchProductLine(
                product: product,
                label: matchProductLineLabel(locale, product, categories),
              ),
          ],
          if (termsPricing != null && sizePriced) ...[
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

/// One product line on a proposal: its catalogue name, quantity and line
/// weight. Declared value is never exposed to either party here.
class _MatchProductLine extends StatelessWidget {
  const _MatchProductLine({required this.product, required this.label});

  final MatchParcelProduct product;
  final String label;

  @override
  Widget build(BuildContext context) {
    final l = L.of(context);
    final text = Theme.of(context).textTheme;
    final weight = formatWeight(context, product.totalWeightKg);
    return Padding(
      padding: const EdgeInsets.only(top: AppSpace.md),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (label.isNotEmpty)
            Text(
              label,
              style: text.titleSmall?.copyWith(fontWeight: FontWeight.w700),
            ),
          if (product.totalWeightKg != null && product.quantity > 0)
            DetailRow(
              label: l.parcelQuantity,
              value: Text('${product.quantity}'),
            ),
          if (weight.isNotEmpty)
            DetailRow(label: l.parcelLineWeight, value: Text(weight)),
        ],
      ),
    );
  }
}

class _CounterpartyRow extends StatelessWidget {
  const _CounterpartyRow({required this.match, required this.viewerId});

  final Match match;
  final int viewerId;

  @override
  Widget build(BuildContext context) {
    final name = match.counterpartyName(viewerId).trim();
    if (name.isEmpty) return const SizedBox.shrink();
    return Row(
      children: [
        AppAvatar(
          initials: initialsFor(name),
          name: name,
          photo: match.counterpartyPhoto(viewerId),
          size: 32,
        ),
        const SizedBox(width: AppSpace.md),
        Expanded(
          child: Text(
            name,
            style: Theme.of(
              context,
            ).textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ),
      ],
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

class _DecisionCard extends StatelessWidget {
  const _DecisionCard({
    required this.offer,
    required this.viewerId,
    required this.perspective,
    required this.counterpartyName,
    required this.onDeadlinePassed,
    this.updated = false,
  });

  final Offer offer;
  final int viewerId;
  final MoneyPerspective perspective;
  final String counterpartyName;

  /// The countdown reached zero while this offer was on screen.
  final VoidCallback onDeadlinePassed;

  /// The figures changed while this offer was on screen.
  final bool updated;

  @override
  Widget build(BuildContext context) {
    final l = L.of(context);
    final c = context.colors;
    final locale = Localizations.localeOf(context);
    final text = Theme.of(context).textTheme;
    final reward = offer.travelerReward;
    final fee = offer.platformFee;
    final isSender = perspective.isSender;
    final travelerTotal = offer.travelerTotal;
    final senderTotal = offer.senderTotalWithBoost;
    final boost = offer.boostTravelerBonus;
    final hasBoost = offer.hasBoost;
    final pending = offer.status == OfferStatus.pending;

    if (offer.status == OfferStatus.expired) {
      return InfoNotice(
        title: l.offerExpiredTitle,
        message: isSender
            ? l.offerExpiredBodySender
            : l.offerExpiredBodyTraveler,
        tone: StatusTone.neutral,
        icon: Icons.timer_off_rounded,
      );
    }

    final copy = offerStatusCopy(context, offer.status);
    // Paying for a bigger Boost can still change a pending offer. Say so, once,
    // rather than let a figure move without explanation.
    final provisionalBoostNote =
        hasBoost &&
            !offer.canConfirmTotal &&
            offer.boostTermsStatus == BoostTermsStatus.provisional
        ? (isSender
              ? l.offerBoostIncludedSender(boost!.format(locale))
              : l.offerBoostIncludedTraveler(boost!.format(locale)))
        : null;

    final String? heading;
    if (pending) {
      heading = isSender
          ? l.offerWaitingForAnswer(counterpartyName)
          : offer.isAwaiting(viewerId)
          ? l.offerTravelerHeading(counterpartyName)
          : l.offerWaitingForAnswer(counterpartyName);
    } else if (offer.status == OfferStatus.accepted) {
      heading = l.offerAcceptedTitle;
    } else {
      heading = null;
    }

    final senderLines = offer.hasTotals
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
              MoneyLine(label: l.moneyTravelerReceives, amount: travelerTotal!),
            if (fee != null) MoneyLine(label: l.moneyPlatformFee, amount: fee),
            if (offer.boostPlatformFee?.isPositive ?? false)
              MoneyLine(
                label: l.moneyBoostFee,
                amount: offer.boostPlatformFee!,
              ),
            MoneyLine.total(label: l.moneyYouPay, amount: senderTotal!),
          ]
        : [
            if (reward != null)
              MoneyLine(label: l.moneyBaseReward, amount: reward),
            if (fee != null) MoneyLine(label: l.moneyPlatformFee, amount: fee),
            if (offer.senderTotal != null)
              MoneyLine.total(
                label: l.moneyTotalExcludingBoost,
                amount: offer.senderTotal!,
              ),
          ];

    final senderHero = senderTotal ?? offer.senderTotal;

    return AppCard(
      accent: pending
          ? (offer.isAwaiting(viewerId) ? StatusTone.action : null)
          : copy.tone,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (!pending && offer.status != OfferStatus.expired) ...[
            StatusPill(
              label: copy.label,
              tone: copy.tone,
              icon: copy.icon,
              compact: true,
            ),
            const SizedBox(height: AppSpace.md),
          ],
          if (heading != null) ...[
            Text(
              heading,
              style: text.titleMedium?.copyWith(fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: AppSpace.md),
          ],
          if (pending)
            OfferDeadline(
              offer: offer,
              viewerId: viewerId,
              onElapsed: onDeadlinePassed,
            ),
          if (pending) const SizedBox(height: AppSpace.lg),

          if (updated) ...[
            InfoNotice(
              message: l.offerEconomicsUpdated,
              tone: StatusTone.progress,
              icon: Icons.update_rounded,
            ),
            const SizedBox(height: AppSpace.md),
          ],

          // Every figure is a server field. The sender gets the payment
          // build-up in a collapsible section; the traveller gets the one
          // amount they earn and no checkout framing.
          if (isSender) ...[
            if (senderHero != null) ...[
              MoneyHero(amount: senderHero, label: l.offerYouPaid),
              const SizedBox(height: AppSpace.md),
            ],
            ParcelCollapsibleSection(
              title: l.moneyBreakdownTitle,
              child: MoneyBreakdown(
                explainer: l.moneyRewardNotReduced,
                lines: senderLines,
              ),
            ),
          ] else if (travelerTotal != null) ...[
            // The dominant number is what the traveller is actually paid.
            MoneyHero(amount: travelerTotal, label: l.offerYouEarn),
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
            MoneyHero(amount: reward, label: l.moneyBaseReward),

          if (provisionalBoostNote != null) ...[
            const SizedBox(height: AppSpace.sm),
            Text(
              provisionalBoostNote,
              style: text.bodySmall?.copyWith(color: c.textSecondary),
            ),
          ],

          if (!isSender && pending) ...[
            const SizedBox(height: AppSpace.lg),
            Text(
              l.offerAcceptTravelerBody,
              style: text.bodyMedium?.copyWith(color: c.textSecondary),
            ),
          ],

          if (offer.note.isNotEmpty) ...[
            const SizedBox(height: AppSpace.lg),
            AppInsetGroup(child: Text(offer.note, style: text.bodyMedium)),
          ],
        ],
      ),
    );
  }
}

/// The history of what has happened to this request, folded below the current
/// decision. Every row is a server timestamp and status.
class _OfferHistory extends StatelessWidget {
  const _OfferHistory({required this.offer});

  final Offer offer;

  @override
  Widget build(BuildContext context) {
    final l = L.of(context);
    final c = context.colors;
    final locale = Localizations.localeOf(context);
    final entries = <({String label, DateTime? at})>[
      if (offer.createdAt != null)
        (label: l.offerHistoryRequestSent, at: offer.createdAt),
      if (offer.status == OfferStatus.accepted)
        (
          label: l.offerStatusAccepted,
          at: offer.respondedAt ?? offer.updatedAt,
        ),
      if (offer.status == OfferStatus.declined)
        (
          label: l.offerStatusDeclined,
          at: offer.respondedAt ?? offer.updatedAt,
        ),
      if (offer.status == OfferStatus.withdrawn)
        (
          label: l.offerStatusWithdrawn,
          at: offer.respondedAt ?? offer.updatedAt,
        ),
      if (offer.status == OfferStatus.expired)
        (label: l.offerStatusExpired, at: offer.expiresAt ?? offer.respondedAt),
    ];
    if (entries.isEmpty) return const SizedBox.shrink();

    final tone = offerStatusCopy(context, offer.status).tone;
    return ParcelCollapsibleSection(
      title: l.offerHistoryTitle,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (final entry in entries)
            Padding(
              padding: const EdgeInsets.only(bottom: AppSpace.md),
              child: Row(
                children: [
                  StatusDot(tone: tone),
                  const SizedBox(width: AppSpace.md),
                  Expanded(
                    child: Text(
                      entry.label,
                      style: Theme.of(
                        context,
                      ).textTheme.bodyMedium?.copyWith(color: c.textSecondary),
                    ),
                  ),
                  if (entry.at != null) ...[
                    const SizedBox(width: AppSpace.sm),
                    Text(
                      LocaleFormats.dateTime(locale, entry.at!),
                      style: Theme.of(
                        context,
                      ).textTheme.labelSmall?.copyWith(color: c.textTertiary),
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

/// Why an accept was refused, kept beside the request it refused.
///
/// A payment or fit refusal is a condition, not a failed tap: the traveler's
/// payout setup is missing, the parcel was paid in a currency they cannot
/// receive, their identity check is no longer valid, or the parcel and trip
/// stopped fitting. The traveler is sent to the fix and comes back here.
class _RefusalNotice extends StatelessWidget {
  const _RefusalNotice({
    required this.error,
    required this.onOpenPayout,
    required this.onOpenKyc,
    super.key,
  });

  final ApiException error;
  final VoidCallback onOpenPayout;
  final VoidCallback onOpenKyc;

  @override
  Widget build(BuildContext context) {
    final l = L.of(context);
    var title = l.offerCannotAcceptTitle;
    var tone = StatusTone.waiting;
    var icon = Icons.info_outline_rounded;
    String? actionLabel;
    VoidCallback? onAction;
    final String message;
    final reasons = error.stringListExtra('rejection_codes');

    switch (error.code) {
      case ApiErrorCode.travelerConfirmationRequired:
        message = l.offerTravelerMustConfirm;
      case ApiErrorCode.payoutPreferenceRequired:
        title = l.offerPayoutCurrencyTitle;
        message = l.offerPayoutCurrencyTraveler;
        tone = StatusTone.action;
        icon = Icons.account_balance_wallet_outlined;
        actionLabel = l.offerChoosePayoutCurrency;
        onAction = onOpenPayout;
      case ApiErrorCode.paymentCurrencyNotAccepted:
        title = l.offerPaymentCurrencyTitle;
        message = l.offerPaymentCurrencyTraveler;
        tone = StatusTone.action;
        icon = Icons.account_balance_wallet_outlined;
        actionLabel = l.offerChoosePayoutCurrency;
        onAction = onOpenPayout;
      case ApiErrorCode.fundingRouteUnavailable:
        message = l.offerDepositRouteTraveler;
        icon = Icons.account_balance_wallet_outlined;
        actionLabel = l.payoutMethodsTitle;
        onAction = onOpenPayout;
      case ApiErrorCode.payoutProfilesDisabled:
        message = l.offerPaymentsPaused;
      case ApiErrorCode.travelerKycNotApproved:
        title = l.offerIdentityTitle;
        message = l.offerIdentityTraveler;
        tone = StatusTone.action;
        icon = Icons.verified_user_outlined;
        actionLabel = l.kycStartAction;
        onAction = onOpenKyc;
      case ApiErrorCode.incompatibleCandidate
          when reasons.contains('traveler_kyc_current'):
        title = l.offerIdentityTitle;
        message = l.offerIdentityTraveler;
        tone = StatusTone.action;
        icon = Icons.verified_user_outlined;
        actionLabel = l.kycStartAction;
        onAction = onOpenKyc;
      default:
        title = l.staleTitle;
        message = _doesNotFitMessage(l, reasons);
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
  String _doesNotFitMessage(L l, List<String> reasons) {
    final mapped = rejectionReasons(l, reasons);
    return mapped.isEmpty
        ? l.offerNoLongerFits
        : '${l.carryIncompatible}\n${mapped.map((r) => '• $r').join('\n')}';
  }
}

/// The action bar.
///
/// Rendered entirely from `allowed_actions`. If the server sends nothing, this
/// shows nothing — which is the correct answer for a closed request.
class _Actions extends ConsumerWidget {
  const _Actions({
    required this.matchId,
    required this.busy,
    required this.disabled,
    required this.onAccept,
    required this.onConfirmTotal,
    required this.awaitingConfirmationId,
    required this.onDecline,
    required this.onWithdraw,
  });

  final int matchId;
  final bool busy;
  final bool disabled;
  final Future<void> Function(Offer) onAccept;
  final Future<void> Function(Offer) onConfirmTotal;
  final int? awaitingConfirmationId;
  final Future<void> Function(Offer) onDecline;
  final Future<void> Function(Offer) onWithdraw;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = L.of(context);
    final locale = Localizations.localeOf(context);
    final match = ref.watch(matchDetailProvider(matchId)).value;
    final offer = match?.latestOffer;
    if (offer != null && offer.status == OfferStatus.expired) {
      return _ExpiredNextStep(parcelId: match!.parcelId, matchId: matchId);
    }
    if (offer != null && offer.status == OfferStatus.accepted) {
      final dealId = match?.dealId;
      if (dealId == null) return const SizedBox.shrink();
      return AppButton(
        label: l.offerAcceptedOpenAction,
        icon: Icons.arrow_forward_rounded,
        onPressed: () {
          refreshVolatileState(ref);
          context.openDeal(dealId);
        },
      );
    }
    if (offer == null || !offer.hasAnyAction) return const SizedBox.shrink();

    final showConfirm = offer.travelerTotal != null && offer.canConfirmTotal;
    final hasPrimary = showConfirm || offer.canAccept;
    final acceptLabel = offer.travelerTotal == null
        ? l.offerAccept
        : l.offerAcceptEarn(offer.travelerTotal!.format(locale));
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (showConfirm) ...[
          InfoNotice(
            message: l.offerLoweredBoost(offer.travelerTotal!.format(locale)),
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
        if (offer.canAccept) ...[
          if (showConfirm) const SizedBox(height: AppSpace.sm),
          AppButton(
            label: acceptLabel,
            isLoading: busy,
            onPressed: disabled || awaitingConfirmationId == offer.id
                ? null
                : () => onAccept(offer),
          ),
        ],
        if (offer.canDecline) ...[
          if (hasPrimary) const SizedBox(height: AppSpace.sm),
          AppButton(
            label: l.offerDecline,
            variant: AppButtonVariant.secondary,
            onPressed: disabled ? null : () => onDecline(offer),
          ),
        ],
        if (offer.canWithdraw) ...[
          if (hasPrimary || offer.canDecline)
            const SizedBox(height: AppSpace.sm),
          AppButton(
            label: l.offerWithdraw,
            variant: AppButtonVariant.secondary,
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
