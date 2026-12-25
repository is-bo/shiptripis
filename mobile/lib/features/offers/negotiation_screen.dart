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
/// Each side sees only its own figures: the traveler sees what they are paid
/// (base reward, Boost bonus, and total); the sender sees only the total they
/// pay. Every total here is a server field — this screen never adds anything.
/// Accepting sends only the total this side was shown, and the server refuses
/// if it is no longer what would commit.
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

import '../../core/format/sentences.dart';
import '../../app/app_state.dart';
import '../../app/router.dart';
import '../../core/api/api_exception.dart';
import '../../core/api/error_codes.dart';
import '../../core/format/locale_formats.dart';
import '../../core/live/live_updates.dart';
import '../../core/session/session.dart';
import '../../core/money/local_prices.dart';
import '../../core/money/money.dart';
import '../../data/repositories.dart';
import '../../design/components/feedback.dart';
import '../../design/components/money.dart';
import '../../design/components/navigation.dart';
import '../../design/components/primitives.dart';
import '../../design/components/sheets.dart';
import '../../design/components/status.dart';
import '../../design/components/tracking.dart';
import '../../design/components/trip.dart';
import '../../design/layout/app_scaffold.dart';
import '../../design/tokens.dart';
import '../../design/typography.dart';
import '../../domain/deal.dart';
import '../../domain/location.dart';
import '../../domain/money_perspective.dart';
import '../../domain/offer.dart';
import '../../domain/progress.dart';
import '../../domain/trip_position.dart';
import '../../l10n/app_localizations.dart';
import '../common/details_fold.dart';
import '../common/formatters.dart';
import '../common/next_step.dart' show Perspective;
import '../common/parcel_context.dart';
import '../common/size_pricing_note.dart';
import '../common/status_copy.dart';
import '../common/parcel_photo.dart';
import '../discovery/discovery_actions.dart' show rejectionReasons;
import '../deals/deal_parts.dart' show firstNameOf;
import '../requests/product_lines.dart';
import '../requests/request_labels.dart'
    show itemCategoryLabel, requestWeightLabel;
import 'offer_deadline.dart';
import '../../domain/delivery_request.dart' show ItemCategory;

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
    final account = ref.read(accountProvider);
    final match = ref.read(matchDetailProvider(widget.matchId)).value;
    final perspective = account == null
        ? null
        : match?.moneyPerspectiveFor(account.id);
    if (perspective == null) return;
    setState(() => _acceptPending = true);
    try {
      final l = L.of(context);
      final isSender = perspective.isSender;
      final total = offer.amountFor(perspective);
      final confirmed = await confirmAction(
        context,
        title: total == null
            ? l.offerAccept
            : isSender
            ? l.offerAcceptSenderConfirmTitle(
                total.textFor(context, MoneySide.pays),
              )
            : l.offerAcceptTravelerConfirmTitle(
                total.textFor(context, MoneySide.earns),
              ),
        body: isSender ? l.offerAcceptSenderBody : l.offerAcceptTravelerBody,
        confirmLabel: l.offerAccept,
      );
      if (!confirmed || !mounted) return;

      await _run(offer, () async {
        // Send back only the total this side was shown. If the sender raised
        // their Boost in the meantime the server refuses, the screen refreshes,
        // and the user is told the amount moved.
        final deal = await ref
            .read(matchingRepositoryProvider)
            .accept(
              offer.id,
              shownTravelerTotal: isSender ? null : offer.travelerTotal,
              shownSenderTotal: isSender ? offer.senderTotalWithBoost : null,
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
    final deciding = account != null && _decides(match.value, account.id);
    final photoId = deciding ? match.value?.parcel?.itemPhotoMediaId : null;
    final photo = photoId != null;

    return AppScaffold(
      // The page opens with the person or the parcel itself.
      topBar: AppTopBar(
        title: title,
        showTitle: false,
        showBack: true,
        foreground: photo ? context.colors.onBrand : null,
        leading: photo ? const PhotoBackButton() : null,
      ),
      fullBleed: photo,
      extendBodyBehindTopBar: photo,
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
          final offer = data.latestOffer;
          List<Widget> inset(List<Widget> children) => !photo
              ? children
              : [
                  Stack(
                    children: [
                      ParcelPhotoHead(
                        requestId: data.parcelId,
                        mediaId: photoId,
                      ),
                      if (offer != null)
                        PositionedDirectional(
                          start: AppSpace.gutter,
                          end: AppSpace.gutter,
                          bottom: AppSpace.md,
                          child: Align(
                            alignment: AlignmentDirectional.centerStart,
                            child: DecoratedBox(
                              decoration: BoxDecoration(
                                color: context.colors.surface,
                                borderRadius: AppRadius.rPill,
                              ),
                              child: Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: AppSpace.md,
                                  vertical: AppSpace.xs,
                                ),
                                child: _deadline(offer, account.id),
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                  Padding(
                    padding: AppScrollPadding.pageWithFooter(
                      context,
                      top: AppSpace.lg,
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: children,
                    ),
                  ),
                ];

          final paidRate =
              perspective.isSender &&
                  offer?.status == OfferStatus.accepted &&
                  data.dealId != null
              ? ref.watch(dealDetailProvider(data.dealId!)).value?.paidRate
              : null;

          return LocalMoney.paid(
            rate: paidRate,
            child: RefreshIndicator(
              onRefresh: () async {
                ref.invalidate(matchDetailProvider(widget.matchId));
              },
              child: ListView(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: photo
                    ? EdgeInsets.zero
                    : AppScrollPadding.pageWithFooter(
                        context,
                        top: AppSpace.sm,
                      ),
                children: inset([
                  if (offer != null)
                    if (_refusal case final refusal?
                        when refusal.offerId == offer.id) ...[
                      _RefusalNotice(
                        key: _refusalKey,
                        error: refusal.error,
                        onOpenPayout: () =>
                            _openFix(() => context.openPayoutMethods()),
                        onOpenKyc: () => _openFix(context.openKyc),
                      ),
                      const SizedBox(height: AppSpace.lg),
                    ],
                  if (offer != null && _updatedOfferId == offer.id) ...[
                    InfoNotice(
                      message: l.offerEconomicsUpdated,
                      tone: StatusTone.progress,
                      icon: Icons.update_rounded,
                    ),
                    const SizedBox(height: AppSpace.md),
                  ],
                  if (deciding)
                    ..._decide(
                      context,
                      l,
                      data,
                      offer!,
                      account.id,
                      onPhoto: photo,
                    )
                  else
                    ..._told(context, l, data, offer, account.id, perspective),
                ]),
              ),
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

  /// Whether the page asks this viewer, the traveler, for a yes or a no.
  static bool _decides(Match? match, int viewerId) {
    final offer = match?.latestOffer;
    return offer != null &&
        offer.status == OfferStatus.pending &&
        match!.moneyPerspectiveFor(viewerId)?.isSender == false &&
        (offer.isAwaiting(viewerId) ||
            offer.canAccept ||
            offer.canConfirmTotal);
  }

  Widget _deadline(Offer offer, int viewerId) => OfferDeadline(
    offer: offer,
    viewerId: viewerId,
    onElapsed: () => refreshVolatileState(ref),
  );

  /// The city alone: its country is the flag beside it.
  static String _city(AppLocation? end) {
    final city = (end?.city ?? '').trim();
    return city.isNotEmpty ? city : end?.coarseLabel ?? '';
  }

  static String _parcelName(L l, Match match) {
    final parcel = match.parcel;
    if (parcel == null) return l.parcelFallbackName;
    final title = parcel.title.trim();
    return title.isNotEmpty ? title : itemCategoryLabel(l, parcel.category);
  }

  /// The traveler decides: what it is, what it pays, where, when, and for
  /// whom.
  List<Widget> _decide(
    BuildContext context,
    L l,
    Match match,
    Offer offer,
    int viewerId, {
    required bool onPhoto,
  }) {
    final c = context.colors;
    final text = Theme.of(context).textTheme;
    final locale = Localizations.localeOf(context);
    final parcel = match.parcel;
    final name = match.counterpartyName(viewerId);
    final earned = offer.travelerTotal;
    final base = offer.travelerReward;
    final boost = offer.boostTravelerBonus;
    final weight = parcel == null
        ? ''
        : requestWeightLabel(context, parcel.actualWeightKg, parcel.category);

    final collect = collectWords(
      l,
      locale,
      from: parcel?.readyWindowStart,
      to: parcel?.readyWindowEnd,
      zone: parcel?.origin?.timeZone,
    );
    final deadline = parcel?.deadlineAt;
    final deliverZone = parcel?.destination?.timeZone;

    Widget? place(
      AppLocation? end,
      String Function(String) words, {
      String? title,
      String? when,
    }) {
      final label = _city(end);
      if (label.isEmpty) return null;
      return AppRow(
        leading: !CountryMark.has(end!.countryCode)
            ? Icon(
                Icons.place_outlined,
                size: AppIconSize.large,
                color: c.textPrimary,
              )
            : CountryMark(end.countryCode, width: 28),
        title: title ?? placeSentence(words(label)),
        subtitle: when == null ? null : cityWhen(l, label, when),
      );
    }

    return [
      if (!onPhoto) ...[
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: _deadline(offer, viewerId),
        ),
        const SizedBox(height: AppSpace.sm),
      ],
      Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Semantics(
                  header: true,
                  child: Text(
                    _parcelName(l, match),
                    style: text.headlineMedium,
                  ),
                ),
                if (weight.isNotEmpty)
                  Text(
                    weight,
                    style: text.bodyLarge?.copyWith(color: c.textSecondary),
                  ),
              ],
            ),
          ),
          const SizedBox(width: AppSpace.md),
          if (earned ?? base case final amount?)
            Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                OfferFigure(
                  amount: amount,
                  label: earned == null ? l.moneyBaseReward : l.offerYouEarn,
                ),
                if (offer.hasBoost &&
                    earned != null &&
                    base != null &&
                    boost != null)
                  Padding(
                    padding: const EdgeInsets.only(top: AppSpace.xs),
                    child: Text(
                      l.offerBoostLine(boost.textFor(context, MoneySide.earns)),
                      style: text.bodySmall?.copyWith(color: c.textSecondary),
                    ),
                  ),
              ],
            ),
        ],
      ),
      const SizedBox(height: AppSpace.lg),
      AppRowCard(
        children: [
          ?place(
            parcel?.origin,
            l.offerCollectIn,
            title: collect?.title,
            when: collect?.when,
          ),
          ?place(
            parcel?.destination,
            l.offerDeliverIn,
            title: deadline == null
                ? null
                : l.previewDeliverBy(
                    LocaleFormats.dayMonth(locale, deadline, zone: deliverZone),
                  ),
            when: deadline == null
                ? null
                : LocaleFormats.time(locale, deadline, zone: deliverZone),
          ),
          AppRow(
            leading: AppAvatar(
              initials: initialsFor(name),
              name: name,
              photo: match.counterpartyPhoto(viewerId),
            ),
            title: l.offerTravelerHeading(name),
            subtitle: l.offerAlreadyPaid,
          ),
        ],
      ),
      const SizedBox(height: AppSpace.md),
      _ParcelDetails(match: match, onCard: true),
      if (offer.hasBoost &&
          earned != null &&
          base != null &&
          boost != null &&
          offer.boostTermsStatus == BoostTermsStatus.provisional &&
          !offer.canConfirmTotal) ...[
        HintLine(
          text: l.offerBoostIncludedTraveler(
            boost.textFor(context, MoneySide.earns),
          ),
        ),
        const SizedBox(height: AppSpace.sm),
      ],
      if (offer.note.isNotEmpty) ...[
        AppCard(child: Text(offer.note, style: text.bodyMedium)),
        const SizedBox(height: AppSpace.md),
      ],
      HintLine(text: l.offerAcceptTravelerBody),
      const SizedBox(height: AppSpace.lg),
      DetailsFold(
        children: [
          ..._trackingNumber(match),
          _OfferHistory(offer: offer),
        ],
      ),
    ];
  }

  /// Nothing to decide: the other person, where it stands in one line, and
  /// the trip once there is one.
  List<Widget> _told(
    BuildContext context,
    L l,
    Match match,
    Offer? offer,
    int viewerId,
    MoneyPerspective perspective,
  ) {
    final c = context.colors;
    final text = Theme.of(context).textTheme;
    final locale = Localizations.localeOf(context);
    final isSender = perspective.isSender;
    final name = match.counterpartyName(viewerId);
    final parcel = match.parcel;
    final boost = offer?.boostTravelerBonus;

    final accepted = offer?.status == OfferStatus.accepted;
    final dealId = match.dealId;
    final deal = !accepted || dealId == null
        ? null
        : ref.watch(dealDetailProvider(dealId)).value;
    final tracking = deal?.tracking ?? const <TrackingLeg>[];
    final legs = (deal?.route?.legs ?? const <DealRouteLeg>[])
        .where((leg) => leg.carriesParcel)
        .toList(growable: false);
    final leaves = legs.isEmpty
        ? null
        : legTime(legs.first, tracking, ProgressKind.departed);
    final arrives = legs.isEmpty
        ? null
        : legTime(legs.last, tracking, ProgressKind.arrived);

    final String title;
    String? line;
    switch (offer?.status) {
      case null:
        title = l.offerEmptyTitle;
        line = l.offerEmptyBody;
      case OfferStatus.pending:
        title = personSentence(l.offerWaitingForAnswer(name));
      case OfferStatus.accepted:
        title = isSender
            ? l.offerSaidYes(firstNameOf(name))
            : l.offerAcceptedTitle;
        line = l.offerAgreeWhereWhen;
      case OfferStatus.expired:
        title = l.offerExpiredTitle;
        line = isSender ? l.offerExpiredBodySender : l.offerExpiredBodyTraveler;
      case final status:
        title = offerStatusCopy(context, status).label;
    }

    return [
      SizedBox(height: accepted ? AppSpace.xxl : AppSpace.sm),
      Center(
        child: AppAvatar(
          initials: initialsFor(name),
          name: name,
          photo: match.counterpartyPhoto(viewerId),
          size: accepted ? 108 : 76,
        ),
      ),
      const SizedBox(height: AppSpace.lg),
      Semantics(
        header: true,
        liveRegion: true,
        child: Text(
          title,
          textAlign: TextAlign.center,
          style: accepted ? text.headlineLarge : text.headlineMedium,
        ),
      ),
      if (line != null) ...[
        const SizedBox(height: AppSpace.xs),
        Text(
          line,
          textAlign: TextAlign.center,
          style: text.bodyLarge?.copyWith(color: c.textSecondary),
        ),
      ],
      if (offer != null && offer.status == OfferStatus.pending) ...[
        const SizedBox(height: AppSpace.sm),
        Center(
          child: OfferDeadline(
            offer: offer,
            viewerId: viewerId,
            onElapsed: () => refreshVolatileState(ref),
          ),
        ),
      ],
      const SizedBox(height: AppSpace.lg),
      if (legs.isNotEmpty) ...[
        AppCard(
          child: TripTimes(
            mode: legs.first.mode,
            from: _end(locale, legs.first.origin, leaves),
            to: _end(locale, legs.last.destination, arrives),
          ),
        ),
        const SizedBox(height: AppSpace.md),
      ] else ...[
        ParcelContextHeader(
          compact: true,
          perspective: isSender ? Perspective.sending : Perspective.carrying,
          title: _parcelName(l, match),
          category: parcel?.category ?? ItemCategory.unknown,
          fromLabel: _city(parcel?.origin),
          toLabel: _city(parcel?.destination),
          weightKg: parcel?.actualWeightKg,
        ),
        const SizedBox(height: AppSpace.md),
      ],
      if (offer != null &&
          offer.status == OfferStatus.pending &&
          offer.hasBoost &&
          offer.boostTermsStatus == BoostTermsStatus.provisional) ...[
        if (isSender) ...[
          HintLine(text: l.offerBoostIncludedSender),
          const SizedBox(height: AppSpace.md),
        ] else if (boost != null) ...[
          HintLine(
            text: l.offerBoostIncludedTraveler(
              boost.textFor(context, MoneySide.earns),
            ),
          ),
          const SizedBox(height: AppSpace.md),
        ],
      ],
      DetailsFold(
        children: [
          _ParcelDetails(match: match),
          ..._trackingNumber(match),
          if (offer != null) ...[
            if (offer.note.isNotEmpty) ...[
              Text(offer.note, style: text.bodyMedium),
              const SizedBox(height: AppSpace.md),
            ],
            if (isSender) ...[
              if (_senderLines(l, offer) case final lines
                  when lines.isNotEmpty) ...[
                MoneyBreakdown(side: MoneySide.pays, lines: lines),
                const SizedBox(height: AppSpace.md),
              ],
            ] else if (offer.travelerTotal ?? offer.travelerReward
                case final amount?) ...[
              DetailRow(
                label: l.offerYouEarn,
                value: MoneyText(
                  amount,
                  side: MoneySide.earns,
                  showEuros: true,
                  alignment: CrossAxisAlignment.start,
                ),
              ),
              const SizedBox(height: AppSpace.md),
            ],
            _OfferHistory(offer: offer),
          ],
        ],
      ),
    ];
  }

  static TripEnd _end(Locale locale, DealRouteEndpoint? end, DateTime? at) =>
      TripEnd(
        place: end == null
            ? ''
            : end.isAirport && (end.parentName ?? '').isNotEmpty
            ? end.parentName!
            : end.displayLabel.isNotEmpty
            ? end.displayLabel
            : end.name,
        countryCode: end?.countryCode,
        time: at == null
            ? null
            : LocaleFormats.time(locale, at, zone: end?.timeZone),
      );
}

/// What the sender pays, as one server-published total.
List<MoneyLine> _senderLines(L l, Offer offer) {
  if (offer.senderTotalWithBoost case final total?) {
    return [MoneyLine.total(label: l.offerYouPaid, amount: total)];
  }
  if (offer.senderTotal case final total?) {
    return [MoneyLine.total(label: l.moneyTotalExcludingBoost, amount: total)];
  }
  return const [];
}

/// What the traveler earns, beside the parcel's name.
class OfferFigure extends StatelessWidget {
  const OfferFigure({required this.amount, required this.label, super.key});

  final Money amount;
  final String label;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return MergeSemantics(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Text(
            label,
            style: Theme.of(
              context,
            ).textTheme.titleSmall?.copyWith(color: c.success),
          ),
          MoneyText(
            amount,
            side: MoneySide.earns,
            showEuros: true,
            style: AppTypography.figure(context, color: c.success),
          ),
        ],
      ),
    );
  }
}

/// The parcel's weight, size, fragility, handling note and product lines, as
/// the sender wrote them, so the traveler sees what they carry.
class _ParcelDetails extends StatelessWidget {
  const _ParcelDetails({required this.match, this.onCard = false});

  final Match match;

  /// On a card of its own rather than inside one.
  final bool onCard;

  @override
  Widget build(BuildContext context) {
    final l = L.of(context);
    final c = context.colors;
    final text = Theme.of(context).textTheme;
    final parcel = match.parcel;
    if (parcel == null) return const SizedBox.shrink();
    final products = parcel.products;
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

    final facts = Column(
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
          ProductLines(products: products),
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
    );
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpace.md),
      child: onCard ? AppCard(child: facts) : facts,
    );
  }
}

/// The money a viewer is actually shown for one offer, in minor units.
///
/// Compared, never computed: it is how the screen notices that a re-read
/// changed what it had on display. A record, so equality is by value, and each
/// side tracks only its own figures.
typedef _ShownFigures = (int?, int?);

_ShownFigures _shownFigures(Offer offer, MoneyPerspective perspective) =>
    perspective.isSender
    ? (offer.senderTotalWithBoost?.minorUnits, offer.senderTotal?.minorUnits)
    : (offer.travelerTotal?.minorUnits, offer.boostTravelerBonus?.minorUnits);

List<Widget> _trackingNumber(Match match) => [
  if ((match.trackingNumber ?? '').trim().isNotEmpty) ...[
    TrackingNumberView(number: match.trackingNumber, dense: true),
    const SizedBox(height: AppSpace.sm),
  ],
];

/// The history of what has happened to this request. Every row is a server timestamp and status.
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
    final tone = offerStatusCopy(context, offer.status).tone;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (entries.isNotEmpty)
          Text(
            l.offerHistoryTitle,
            style: Theme.of(context).textTheme.titleSmall,
          ),
        const SizedBox(height: AppSpace.sm),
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
    final match = ref.watch(matchDetailProvider(matchId)).value;
    final offer = match?.latestOffer;
    if (offer != null && offer.status == OfferStatus.expired) {
      return _ExpiredNextStep(parcelId: match!.parcelId, matchId: matchId);
    }
    if (offer != null && offer.status == OfferStatus.accepted) {
      final dealId = match?.dealId;
      if (dealId == null) return const SizedBox.shrink();
      final viewerId = ref.watch(accountProvider)?.id;
      final name = viewerId == null
          ? ''
          : firstNameOf(match?.counterpartyName(viewerId));
      return Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          AppButton(
            label: name.isEmpty ? l.dealOpenChat : l.chatWith(name),
            icon: Icons.chat_bubble_outline_rounded,
            onPressed: () {
              refreshVolatileState(ref);
              context.openChatThread(matchId, dealId: dealId);
            },
          ),
          const SizedBox(height: AppSpace.xs),
          AppButton(
            label: l.offerSeeDelivery,
            variant: AppButtonVariant.tertiary,
            onPressed: () {
              refreshVolatileState(ref);
              context.openDeal(dealId);
            },
          ),
        ],
      );
    }
    if (offer == null || !offer.hasAnyAction) return const SizedBox.shrink();

    final showConfirm = offer.travelerTotal != null && offer.canConfirmTotal;
    final yes = showConfirm
        ? AppButton(
            label: l.actionConfirm,
            isLoading: busy,
            onPressed: disabled ? null : () => onConfirmTotal(offer),
          )
        : offer.canAccept
        ? AppButton(
            label: l.offerYes,
            isLoading: busy,
            onPressed: disabled || awaitingConfirmationId == offer.id
                ? null
                : () => onAccept(offer),
          )
        : null;
    final no = offer.canDecline
        ? AppButton(
            label: l.offerNo,
            variant: AppButtonVariant.outline,
            onPressed: disabled ? null : () => onDecline(offer),
          )
        : null;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (showConfirm) ...[
          InfoNotice(
            message: l.offerLoweredBoost(
              offer.travelerTotal!.textFor(context, MoneySide.earns),
            ),
            icon: Icons.price_change_outlined,
            tone: StatusTone.action,
          ),
          const SizedBox(height: AppSpace.sm),
        ],
        if (yes != null && no != null)
          LayoutBuilder(
            builder: (context, constraints) =>
                constraints.maxWidth <
                    240 * MediaQuery.textScalerOf(context).scale(1)
                ? Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      yes,
                      const SizedBox(height: AppSpace.sm),
                      no,
                    ],
                  )
                : Row(
                    children: [
                      Expanded(flex: 4, child: no),
                      const SizedBox(width: AppSpace.md),
                      Expanded(flex: 9, child: yes),
                    ],
                  ),
          )
        else ...[
          ?yes,
          ?no,
        ],
        if (offer.canWithdraw) ...[
          if (yes != null || no != null) const SizedBox(height: AppSpace.sm),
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
