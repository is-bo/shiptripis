/// One delivery request, as its sender sees it.
///
/// The parcel workspace before a traveler is booked: the same identity header
/// and one-action status card as the delivery screen, the asks sent, then the
/// details, price and dates folded away. A request that has a deal shows it as
/// booked and opens the delivery screen instead of pretending it is still
/// looking for a traveler.
///
/// The traveler's reward is the fixed price frozen when the request was paid
/// for and posted. Every action is the server's pricing contract, falling back
/// to [RequestStatus] only while it loads.
library;

import 'dart:async';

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
import '../../core/time/place_clock.dart';
import '../../core/money/money.dart';
import '../../data/repositories.dart';
import '../../design/components/feedback.dart';
import '../../design/components/images.dart';
import '../../design/components/money.dart';
import '../../design/components/navigation.dart';
import '../../design/components/place.dart';
import '../../design/components/primitives.dart';
import '../../design/components/route.dart';
import '../../design/components/sheets.dart';
import '../../design/components/status.dart';
import '../../design/components/trip.dart';
import '../../design/components/tracking.dart';
import '../../design/identity.dart';
import '../../design/layout/app_scaffold.dart';
import '../../design/tokens.dart';
import '../../domain/delivery_request.dart';
import '../../domain/location.dart';
import '../../domain/offer.dart';
import '../../domain/payment.dart';
import '../../domain/pricing.dart';
import '../../l10n/app_localizations.dart';
import '../common/delivery_card.dart';
import '../common/formatters.dart';
import '../common/parcel_moment.dart';
import '../common/status_copy.dart';
import '../offers/offer_deadline.dart';
import 'product_lines.dart';
import 'request_dates_sheet.dart';
import 'request_labels.dart';

final requestPricingProvider = FutureProvider.autoDispose
    .family<RequestPricing, int>((ref, id) async {
      // A hosted payment can finish after the sender has left checkout.
      ref.onDispose(
        ref
            .read(liveUpdatesProvider)
            .register(LiveResource.request(id), ref.invalidateSelf),
      );
      return ref
          .watch(requestRepositoryProvider)
          .requestPricing(id, cancelToken: cancelOnDispose(ref));
    });

class RequestDetailScreen extends ConsumerStatefulWidget {
  const RequestDetailScreen({required this.requestId, super.key});

  final int requestId;

  @override
  ConsumerState<RequestDetailScreen> createState() =>
      _RequestDetailScreenState();
}

class _RequestDetailScreenState extends ConsumerState<RequestDetailScreen> {
  bool _cancelling = false;

  /// A refusal that has to stay on screen. A toast is the wrong shape for
  /// "this cannot be cancelled here, and here is where it can".
  String? _blockedNotice;

  Future<void> _cancel(
    DeliveryRequest request, {
    String? title,
    String? body,
    String? confirmLabel,
  }) async {
    final l = L.of(context);

    final confirmed = await confirmAction(
      context,
      title: title ?? l.requestCancelConfirmTitle,
      body: body ?? l.requestCancelConfirmBody,
      confirmLabel: confirmLabel ?? l.requestCancelAction,
      cancelLabel: l.actionNotNow,
      isDestructive: true,
    );
    if (!confirmed || !mounted) return;

    setState(() {
      _cancelling = true;
      _blockedNotice = null;
    });

    try {
      await ref.read(requestRepositoryProvider).cancel(request.id);
      if (!mounted) return;
      refreshVolatileState(ref);
      AppSnack.success(context, l.requestCancelled);
      context.pop();
    } on ApiException catch (error) {
      if (!mounted) return;

      // Both of these mean the request moved on while this screen was open.
      // Re-fetch so the buttons stop offering something the server refuses.
      if (error.code.impliesStaleClientState) refreshVolatileState(ref);

      final explanation = switch (error.code) {
        ApiErrorCode.dealCancellationNotAvailable => l.requestCancelViaDealBody,
        ApiErrorCode.parcelNotCancellable => l.requestCancelNotCancellableBody,
        _ => null,
      };

      if (explanation == null) {
        AppSnack.failure(context, error);
      } else {
        setState(() => _blockedNotice = explanation);
      }
    } finally {
      if (mounted) setState(() => _cancelling = false);
    }
  }

  Future<void> _refund(DeliveryRequest request, RequestPricing pricing) async {
    final l = L.of(context);
    final locale = Localizations.localeOf(context);
    final amount = pricing.payment?.refundable;
    await _cancel(
      request,
      title: l.requestRefundConfirmTitle,
      body: amount != null && amount.isPositive
          ? l.requestRefundConfirmBody(amount.format(locale))
          : l.requestCancelConfirmBody,
      confirmLabel: l.requestFullRefundAction,
    );
  }

  Future<void> _extendDeadline(DeliveryRequest request) async {
    final updated = await showAppSheet<bool>(
      context,
      builder: (_) => RequestDatesSheet(
        requestId: request.id,
        initialReadyStart: request.readyWindowStart,
        initialReadyEnd: request.readyWindowEnd,
        initialDeadline: request.deadlineAt,
        pickupZone: request.pickupPlace?.timeZone,
        deliveryZone: request.deliveryPlace?.timeZone,
      ),
    );
    if (updated != true || !mounted) return;
    refreshVolatileState(ref);
    ref.invalidate(requestPricingProvider(request.id));
    AppSnack.success(context, L.of(context).updateParcelDone);
  }

  static String? _firstName(String? name) {
    final trimmed = (name ?? '').trim();
    if (trimmed.isEmpty) return null;
    return trimmed.split(RegExp(r'\s+')).first;
  }

  @override
  Widget build(BuildContext context) {
    final l = L.of(context);
    final request = ref.watch(requestDetailProvider(widget.requestId));
    final data = request.value;
    void refresh() {
      ref.invalidate(requestDetailProvider(widget.requestId));
      ref.invalidate(requestPricingProvider(widget.requestId));
    }

    if (data == null) {
      return AppScaffold(
        topBar: AppTopBar(title: l.requestDetailTitle, showBack: true),
        body: RefreshIndicator(
          onRefresh: () async => refresh(),
          child: AsyncView<DeliveryRequest>(
            value: request,
            onRetry: refresh,
            loading: () => ListView(
              padding: AppScrollPadding.page(context),
              children: const [SkeletonDetail()],
            ),
            data: (_) => const SizedBox.shrink(),
          ),
        ),
      );
    }

    final pricingAsync = ref.watch(requestPricingProvider(data.id));
    final pricing = pricingAsync.asData?.value;
    final deadlinePassed =
        (data.status == RequestStatus.open ||
            data.status == RequestStatus.pendingApproval) &&
        (pricing != null ? pricing.deadlinePassed : data.deadlinePassed);
    final bookedByStatus = switch (data.status) {
      RequestStatus.matched ||
      RequestStatus.inTransit ||
      RequestStatus.delivered ||
      RequestStatus.completed => true,
      _ => false,
    };
    Match? dealMatch;
    if (bookedByStatus) {
      final matches = ref.watch(matchesProvider).value ?? const <Match>[];
      for (final match in matches) {
        if (match.parcelId == data.id && match.hasDeal) {
          dealMatch = match;
          break;
        }
      }
    }
    final stand = _standOf(
      context,
      l,
      data,
      pricing: pricing,
      deadlinePassed: deadlinePassed,
      booked: bookedByStatus,
      dealMatch: dealMatch,
    );
    final timedOut = data.status == RequestStatus.open && deadlinePassed;
    final canCancel =
        data.status.isCancellableAsRequest &&
        (pricing?.actions.canCancel ?? true);

    return AppScaffold(
      topBar: AppTopBar(
        title: stand.title,
        subtitle: stand.explanation,
        showTitle: !timedOut,
        showBack: true,
        middle: Center(
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: StatusPill(
              label: stand.pill.label,
              tone: stand.pill.tone,
              icon: stand.pill.icon,
              semanticPrefix: l.a11yStatusPrefix,
              compact: true,
            ),
          ),
        ),
        actions: [
          _MoreMenu(
            busy: _cancelling,
            onDetails: () => _openDetails(data.id),
            onCancel: canCancel ? () => _cancel(data) : null,
          ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: () async => refresh(),
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: stand.action == null
              ? AppScrollPadding.page(context, top: AppSpace.xs)
              : AppScrollPadding.pageWithFooter(context, top: AppSpace.xs),
          children: [
            if (_blockedNotice != null) ...[
              InfoNotice(
                title: l.cancelNotAllowedTitle,
                message: _blockedNotice!,
                tone: StatusTone.waiting,
                icon: Icons.info_outline_rounded,
              ),
              const SizedBox(height: AppSpace.md),
            ],
            if (timedOut)
              ..._timedOut(
                context,
                l,
                data,
                pricing,
                pricingError: pricing == null && pricingAsync.hasError
                    ? pricingAsync.error
                    : null,
                onRetryPricing: () =>
                    ref.invalidate(requestPricingProvider(data.id)),
              )
            else
              ..._parcel(
                context,
                l,
                data,
                pricing: pricing,
                travelerName: _firstName(dealMatch?.travelerName),
                canBoost:
                    !bookedByStatus &&
                    !deadlinePassed &&
                    data.status == RequestStatus.open,
              ),
            if (data.status != RequestStatus.awaitingDeposit &&
                data.status != RequestStatus.pendingApproval &&
                data.status != RequestStatus.rejected &&
                !bookedByStatus)
              _MatchesSection(requestId: data.id),
          ],
        ),
      ),
      footer: stand.action,
    );
  }

  void _openDetails(int requestId) => unawaited(
    showAppSheet<void>(
      context,
      builder: (_) => _DetailsSheet(requestId: requestId),
    ),
  );

  /// Where the parcel stands: the page's words, its pill and its one button.
  ({String title, String? explanation, StatusCopy pill, Widget? action})
  _standOf(
    BuildContext context,
    L l,
    DeliveryRequest request, {
    required RequestPricing? pricing,
    required bool deadlinePassed,
    required bool booked,
    required Match? dealMatch,
  }) {
    final base = requestStatusCopy(context, request.status);
    if (booked) {
      final name = _firstName(dealMatch?.travelerName);
      final dealId = dealMatch?.dealId;
      return (
        title: name == null ? base.label : l.requestBookedWith(name),
        explanation: l.requestBookedExplain,
        pill: base,
        action: dealId == null
            ? null
            : AppButton(
                label: l.paymentSuccessViewDeliveryAction,
                onPressed: () => context.openDeal(dealId),
              ),
      );
    }
    // The dates sheet moves the deadline; the price stays.
    final extend = pricing == null
        ? null
        : AppButton(
            label: l.requestExtendDeadlineAction,
            onPressed: pricing.actions.canExtendDeadline
                ? () => _extendDeadline(request)
                : null,
          );
    switch (request.status) {
      case RequestStatus.awaitingDeposit:
        return (
          title: l.requestNotPublishedTitle,
          explanation: l.requestAwaitingDepositNotice,
          pill: base,
          action: pricing?.actions.canPay == false
              ? null
              : _PostingPaymentButton(requestId: request.id),
        );
      case RequestStatus.pendingApproval:
        final autoRefundAt = deadlinePassed ? pricing?.autoRefundAt : null;
        return (
          title: l.parcelApprovalTitle,
          explanation: [
            l.parcelApprovalPostPaymentBody,
            if (autoRefundAt != null)
              datedSentence(
                l.requestDeadlineAutoRefund(
                  LocaleFormats.dayMonth(
                    Localizations.localeOf(context),
                    autoRefundAt,
                    zone: request.deliveryPlace?.timeZone,
                  ),
                ),
              ),
          ].join(' '),
          pill: base,
          action: deadlinePassed ? extend : null,
        );
      case RequestStatus.rejected:
        return (
          title: l.parcelRejectedTitle,
          explanation: l.parcelRejectedBody,
          pill: switch ((pricing?.payment?.orderStatus ?? '').toLowerCase()) {
            'refund_pending' => StatusCopy(
              label: l.parcelRefundPending,
              tone: StatusTone.waiting,
              icon: Icons.sync_rounded,
            ),
            'refunded' => StatusCopy(
              label: l.parcelRefunded,
              tone: StatusTone.neutral,
              icon: Icons.undo_rounded,
            ),
            _ => base,
          },
          action: null,
        );
      case RequestStatus.open when deadlinePassed:
        return (
          title: l.requestDeadlinePassedTitle,
          explanation: null,
          pill: StatusCopy(
            label: l.parcelStatusDeadlinePassed,
            tone: StatusTone.waiting,
            icon: Icons.timer_off_rounded,
          ),
          action: extend == null
              ? null
              : Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    extend,
                    const SizedBox(height: AppSpace.sm),
                    Text(
                      l.requestKeepLookingHint,
                      textAlign: TextAlign.center,
                      style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                        color: context.colors.textSecondary,
                      ),
                    ),
                  ],
                ),
        );
      case RequestStatus.open:
        return (
          title: l.requestOpenTitle,
          explanation: l.requestOpenExplain,
          pill: StatusCopy(
            label: l.parcelRailPosted,
            tone: StatusTone.good,
            icon: Icons.check_rounded,
          ),
          action: AppButton(
            label: l.requestFindTraveler,
            onPressed: () => context.openDiscovery(request.id),
          ),
        );
      default:
        return (title: base.label, explanation: null, pill: base, action: null);
    }
  }

  /// The parcel as a ticket, then what can still be done for it.
  List<Widget> _parcel(
    BuildContext context,
    L l,
    DeliveryRequest request, {
    required RequestPricing? pricing,
    required String? travelerName,
    required bool canBoost,
  }) {
    final c = context.colors;
    final text = Theme.of(context).textTheme;
    final locale = Localizations.localeOf(context);
    final quiet = text.bodyMedium?.copyWith(color: c.textSecondary);
    final ready = request.readyWindowStart;
    final deadline = request.deadlineAt;
    final by = deadline == null
        ? null
        : LocaleFormats.dayMonth(
            locale,
            deadline,
            zone: request.deliveryPlace?.timeZone,
          );
    final weight = request.category == ItemCategory.documents
        ? ''
        : formatWeight(context, request.actualWeightKg);
    final held = (pricing?.payment?.orderStatus ?? '').toLowerCase() == 'paid'
        ? pricing!.payment!.paid
        : null;
    final needsApproval = pricing?.requiresApproval ?? request.requiresApproval;
    final boost = pricing?.boost.amount ?? request.boostEur;
    final isBoosted = boost != null && boost.isPositive;
    final canEditBoost = canBoost && (pricing?.actions.canEditBoost ?? false);

    return [
      TicketCard(
        top: requestHasRoute(request)
            ? TripTimes(
                from: TripEnd(
                  place: requestPickupLabel(l, request),
                  countryCode: request.pickupPlace?.countryCode,
                  note: ready == null
                      ? null
                      : l.requestFromDay(
                          LocaleFormats.dayMonth(
                            locale,
                            ready,
                            zone: request.pickupPlace?.timeZone,
                          ),
                        ),
                ),
                to: TripEnd(
                  place: requestDeliveryLabel(l, request),
                  countryCode: request.deliveryPlace?.countryCode,
                  note: by == null ? null : l.requestByDay(by),
                ),
              )
            : Text(l.requestRouteNotRecorded, style: quiet),
        bottom: MergeSemantics(
          child: Semantics(
            button: true,
            child: InkWell(
              key: const ValueKey('parcel-details'),
              onTap: () => _openDetails(request.id),
              child: Row(
                children: [
                  ParcelThumb(
                    category: request.category,
                    requestId: request.id,
                    mediaId: request.itemPhotoMediaId,
                    showKind: false,
                  ),
                  const SizedBox(width: AppSpace.md),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          requestTitleLabel(context, l, request),
                          style: text.titleSmall,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                        ),
                        if (weight.isNotEmpty || held != null)
                          Text(
                            [
                              if (weight.isNotEmpty) weight,
                              if (held != null && held.isPositive)
                                l.requestHeld(held.format(locale)),
                            ].join(' · '),
                            style: quiet,
                          ),
                        if (travelerName != null)
                          Text(l.homeCounterparty(travelerName), style: quiet),
                      ],
                    ),
                  ),
                  Icon(Icons.chevron_right_rounded, color: c.textTertiary),
                ],
              ),
            ),
          ),
        ),
      ),
      const SizedBox(height: AppSpace.md),
      if (request.isTargeted) ...[
        InfoNotice(
          message: l.requestTargetedNotice,
          icon: Icons.person_outline_rounded,
        ),
        const SizedBox(height: AppSpace.md),
      ],
      if (request.status == RequestStatus.awaitingDeposit && needsApproval) ...[
        InfoNotice(
          message: l.parcelApprovalNotice,
          tone: StatusTone.progress,
          icon: Icons.fact_check_outlined,
        ),
        const SizedBox(height: AppSpace.md),
      ],
      if (canBoost && (isBoosted || canEditBoost)) ...[
        AppRowCard(
          children: [
            AppRow(
              icon: Icons.rocket_launch_outlined,
              title: isBoosted ? l.boostSeenFirstNow : l.boostSeenFirst,
              subtitle: isBoosted
                  ? [
                      l.boostCurrentActive(boost.format(locale)),
                      if (!canEditBoost) l.boostNotEditable,
                    ].join('\n')
                  : l.boostAddAction,
              onTap: canEditBoost ? () => context.openBoost(request.id) : null,
            ),
          ],
        ),
        const SizedBox(height: AppSpace.md),
      ],
      if (canBoost && by != null)
        HintLine(
          text: _ifNoOne(context, l, by, pricing),
          icon: Icons.undo_rounded,
          color: c.success,
        ),
    ];
  }

  /// What happens to the money when nobody takes the parcel. The refund day is
  /// said only once the server names it.
  String _ifNoOne(
    BuildContext context,
    L l,
    String by,
    RequestPricing? pricing,
  ) {
    final locale = Localizations.localeOf(context);
    final back = _refundable(pricing);
    return back == null
        ? l.requestIfNoOnePlain(by)
        : l.requestIfNoOne(by, back.format(locale));
  }

  static Money? _refundable(RequestPricing? pricing) {
    final amount = pricing?.payment?.refundable ?? pricing?.payment?.paid;
    return amount != null && amount.isPositive ? amount : null;
  }

  /// Nobody took it by its deadline: the money back, or new dates.
  List<Widget> _timedOut(
    BuildContext context,
    L l,
    DeliveryRequest request,
    RequestPricing? pricing, {
    Object? pricingError,
    VoidCallback? onRetryPricing,
  }) {
    final locale = Localizations.localeOf(context);
    final zone = request.deliveryPlace?.timeZone;
    final deadline = request.deadlineAt;
    final amount = _refundable(pricing);
    final autoRefundAt = pricing?.autoRefundAt;
    return [
      ParcelMoment(
        requestId: request.id,
        request: request,
        title: l.requestDeadlinePassedTitle,
        body: deadline == null
            ? null
            : l.requestHadToArriveBy(
                LocaleFormats.dayMonth(locale, deadline, zone: zone),
              ),
      ),
      if (pricingError != null) ...[
        InlineFailure(error: pricingError, onRetry: onRetryPricing),
        const SizedBox(height: AppSpace.md),
      ],
      AppRowCard(
        children: [
          if (pricing != null)
            AppRow(
              leading: Icon(
                Icons.undo_rounded,
                size: AppIconSize.large,
                color: context.colors.success,
              ),
              title: amount == null
                  ? l.requestFullRefundAction
                  : l.requestGetAmountBack(amount.format(locale)),
              subtitle: l.requestAllOfIt,
              onTap: pricing.actions.canCancel && !_cancelling
                  ? () => _refund(request, pricing)
                  : null,
            ),
          AppRow(
            key: const ValueKey('parcel-details'),
            icon: Icons.receipt_long_outlined,
            title: l.requestDetails,
            onTap: () => _openDetails(request.id),
          ),
        ],
      ),
      if (autoRefundAt != null) ...[
        const SizedBox(height: AppSpace.md),
        HintLine(
          text: datedSentence(
            l.requestDeadlineAutoRefund(
              LocaleFormats.dayMonth(locale, autoRefundAt, zone: zone),
            ),
          ),
          icon: Icons.event_repeat_rounded,
        ),
      ],
      if (pricing != null && pricing.boost.amount.isPositive) ...[
        const SizedBox(height: AppSpace.sm),
        HintLine(
          text: l.boostKeptOrRefunded,
          icon: Icons.rocket_launch_outlined,
        ),
      ],
      const SizedBox(height: AppSpace.md),
    ];
  }
}

/// What is rarely needed: everything about the parcel, and closing it.
class _MoreMenu extends StatelessWidget {
  const _MoreMenu({
    required this.busy,
    required this.onDetails,
    required this.onCancel,
  });

  final bool busy;
  final VoidCallback onDetails;
  final VoidCallback? onCancel;

  @override
  Widget build(BuildContext context) {
    final l = L.of(context);
    final c = context.colors;
    return PopupMenuButton<VoidCallback>(
      enabled: !busy,
      tooltip: l.guestMoreActions,
      icon: Icon(Icons.more_horiz_rounded, color: c.textPrimary),
      onSelected: (act) => act(),
      itemBuilder: (_) => [
        PopupMenuItem(value: onDetails, child: Text(l.requestDetails)),
        if (onCancel case final cancel?)
          PopupMenuItem(
            value: cancel,
            child: Text(
              l.requestCancelAction,
              style: TextStyle(color: c.danger),
            ),
          ),
      ],
    );
  }
}

/// Everything on record about the parcel: what it is, what it costs, when.
class _DetailsSheet extends ConsumerWidget {
  const _DetailsSheet({required this.requestId});

  final int requestId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = L.of(context);
    final request = ref.watch(requestDetailProvider(requestId)).value;
    final pricing = ref.watch(requestPricingProvider(requestId)).value;
    return AppSheet(
      title: request == null
          ? l.requestDetails
          : requestTitleLabel(context, l, request),
      child: request == null
          ? const SkeletonLines(count: 4)
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (requestHasRoute(request))
                  RouteSummary(
                    from: requestPickupLabel(l, request),
                    to: requestDeliveryLabel(l, request),
                    fromCountry: request.pickupPlace?.countryCode,
                    toCountry: request.deliveryPlace?.countryCode,
                  )
                else
                  Text(l.requestRouteNotRecorded),
                const SizedBox(height: AppSpace.md),
                if ((request.trackingNumber ?? '').trim().isNotEmpty) ...[
                  TrackingNumberView(number: request.trackingNumber),
                  const SizedBox(height: AppSpace.md),
                ],
                _ParcelDetails(
                  request: request,
                  pickup: request.pickupLocation,
                  delivery: request.deliveryLocation,
                ),
                SectionHeader(title: l.requestPriceSection),
                _PriceSection(request: request, pricing: pricing),
                SectionHeader(title: l.requestDatesSection),
                _DatesSection(
                  request: request,
                  pickupZone: request.pickupPlace?.timeZone,
                  deliveryZone: request.deliveryPlace?.timeZone,
                  locale: Localizations.localeOf(context),
                ),
              ],
            ),
    );
  }
}

class _PostingPaymentButton extends ConsumerWidget {
  const _PostingPaymentButton({required this.requestId});

  final int requestId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = L.of(context);
    final locale = Localizations.localeOf(context);
    final payment = ref.watch(postingPaymentProvider(requestId)).asData?.value;
    final order = payment?.order;
    final resumable = order?.checkoutState == CheckoutState.resumable;
    final amount =
        order?.outstanding ?? order?.amount ?? payment?.price?.senderTotal;
    return AppButton(
      label: resumable
          ? l.paymentContinueAction
          : amount != null
          ? l.postingPaymentPayAction(amount.format(locale))
          : l.postingPaymentPayActionGeneric,
      icon: Icons.lock_outline_rounded,
      onPressed: () => context.openPostingPayment(requestId),
    );
  }
}

class _ParcelDetails extends StatelessWidget {
  const _ParcelDetails({
    required this.request,
    required this.pickup,
    required this.delivery,
  });

  final DeliveryRequest request;
  final AppLocation? pickup;
  final AppLocation? delivery;

  @override
  Widget build(BuildContext context) {
    final l = L.of(context);
    final text = Theme.of(context).textTheme;
    final c = context.colors;
    final declared = request.declaredValue;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (pickup != null || delivery != null) ...[
          AppInsetGroup(
            child: Column(
              children: [
                if (pickup != null)
                  DetailRow(
                    label: l.requestPickupLocation,
                    value: Text(_placeLabel(pickup!)),
                  ),
                if (delivery != null)
                  DetailRow(
                    label: l.requestDeliveryLocation,
                    value: Text(_placeLabel(delivery!)),
                  ),
                if (pickup != null && !pickup!.isExact) ...[
                  const SizedBox(height: AppSpace.sm),
                  Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: Text(
                      l.locationHiddenUntilFunded,
                      style: text.bodySmall?.copyWith(color: c.textTertiary),
                    ),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: AppSpace.md),
        ],
        if (request.products.isNotEmpty) ...[
          AppInsetGroup(child: ProductLines(products: request.products)),
          const SizedBox(height: AppSpace.md),
        ],
        AppInsetGroup(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (request.products.isEmpty)
                DetailRow(
                  label: l.requestCategory,
                  value: Text(itemCategoryLabel(l, request.category)),
                ),
              // Documents have no weight of their own; the category row says
              // what they are.
              if (request.category != ItemCategory.documents)
                DetailRow(
                  label: l.requestWeight,
                  value: Text(formatWeight(context, request.actualWeightKg)),
                ),
              if (request.hasDimensions)
                DetailRow(
                  label: l.requestDimensions,
                  value: Text(
                    formatDimensions(
                      context,
                      request.lengthCm,
                      request.widthCm,
                      request.heightCm,
                    ),
                  ),
                ),
              if (declared != null)
                DetailRow(
                  label: l.requestDeclaredValue,
                  value: MoneyText(
                    declared,
                    semanticPrefix: l.requestDeclaredValue,
                  ),
                ),
              DetailRow(
                label: l.requestFragile,
                value: Text(
                  request.fragile ? l.requestFragileYes : l.requestNotFragile,
                ),
                icon: request.fragile
                    ? Icons.warning_amber_rounded
                    : Icons.inventory_2_outlined,
              ),
              // The sender's own note to the traveller — the only free text a
              // parcel still carries.
              if (request.handlingNotes.isNotEmpty)
                DetailRow(
                  label: l.requestNoteLabel,
                  value: Text(request.handlingNotes, style: text.bodyLarge),
                ),
              // The required photograph of the item, shown rather than
              // counted. Phase 8F-B made one mandatory precisely so a
              // traveller can see what they are agreeing to carry, and a
              // requirement whose answer nobody can look at is not one.
              if (request.itemPhotoMediaId != null) ...[
                const SizedBox(height: AppSpace.md),
                _ItemPhoto(
                  requestId: request.id,
                  mediaId: request.itemPhotoMediaId!,
                ),
              ],
              // Anything beyond the required one is still only counted: the
              // media list carries an id, a type and a byte count, and each
              // URL costs its own signed round trip.
              if (request.media.length > 1)
                DetailRow(
                  label: l.requestPhotos,
                  value: Text(l.requestPhotoCount(request.media.length)),
                  icon: Icons.photo_library_outlined,
                ),
            ],
          ),
        ),
      ],
    );
  }

  static String _placeLabel(AppLocation place) =>
      place.isExact ? place.displayLabel : place.coarseLabel;
}

class _PriceSection extends StatelessWidget {
  const _PriceSection({required this.request, required this.pricing});

  final DeliveryRequest request;
  final RequestPricing? pricing;

  @override
  Widget build(BuildContext context) {
    final l = L.of(context);
    final price = pricing?.price;
    final boostAmount = pricing?.boost.amount ?? request.boostEur;
    final isBoosted = boostAmount != null && boostAmount.isPositive;
    final terms = pricing?.chosenTerms;
    final reward =
        terms?.travelerTotal ??
        pricing?.boost.totalOfferedReward ??
        request.totalOfferedReward ??
        request.travelerReward ??
        price?.travelerReward;

    final children = <Widget>[];
    if (reward != null) {
      children.add(
        MoneyHero(
          amount: reward,
          label: l.requestTravelerReward,
          caption: isBoosted ? null : l.requestFixedPriceCaption,
        ),
      );
    }
    if (price != null) {
      if (children.isNotEmpty) {
        children.add(const SizedBox(height: AppSpace.md));
      }
      children.add(
        MoneyBreakdown(
          title: l.moneyBreakdownTitle,
          lines: [
            MoneyLine(
              label: isBoosted ? l.moneyBaseReward : l.moneyTravelerReceives,
              amount: price.travelerReward,
            ),
            if (isBoosted)
              MoneyLine(label: l.moneyBoostBonus, amount: boostAmount),
            MoneyLine(label: l.moneyPlatformFee, amount: price.platformFee),
            if (isBoosted && pricing != null)
              MoneyLine(
                label: l.moneyBoostFee,
                amount: terms?.boostFee ?? pricing!.boost.commissionFee,
              ),
            if (isBoosted) ...[
              if (pricing?.payment?.paid ?? terms?.senderTotalWithBoost
                  case final total?)
                MoneyLine.total(label: l.offerYouPaid, amount: total),
            ] else
              MoneyLine.total(label: l.moneyYouPay, amount: price.senderTotal),
          ],
        ),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: children,
    );
  }
}

class _DatesSection extends StatelessWidget {
  const _DatesSection({
    required this.request,
    required this.pickupZone,
    required this.deliveryZone,
    required this.locale,
  });

  final DeliveryRequest request;
  final String? pickupZone;
  final String? deliveryZone;
  final Locale locale;

  @override
  Widget build(BuildContext context) {
    final l = L.of(context);
    return AppInsetGroup(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (request.readyWindowStart != null &&
              request.readyWindowEnd != null)
            DetailRow(
              label: l.requestReadyWindow,
              value: _LocalTime(
                value: LocaleFormats.range(
                  locale,
                  request.readyWindowStart!,
                  request.readyWindowEnd!,
                  zone: pickupZone,
                ),
                city: request.pickupPlace == null
                    ? ''
                    : placeLabel(request.pickupPlace!),
                differs:
                    pickupZone != null &&
                    PlaceClock.differsFromDevice(
                      pickupZone!,
                      request.readyWindowStart!,
                    ),
              ),
            ),
          if (request.deadlineAt != null)
            DetailRow(
              label: l.requestDeadline,
              value: _LocalTime(
                value: LocaleFormats.dateTime(
                  locale,
                  request.deadlineAt!,
                  zone: deliveryZone,
                ),
                city: request.deliveryPlace == null
                    ? ''
                    : placeLabel(request.deliveryPlace!),
                differs:
                    deliveryZone != null &&
                    PlaceClock.differsFromDevice(
                      deliveryZone!,
                      request.deadlineAt!,
                    ),
              ),
              emphasise: request.isExpired,
            ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Matches
// ---------------------------------------------------------------------------

/// Travellers this request has been proposed to.
///
/// Shown once the request is published, including finished ones: "who did I
/// approach and what came of it" is exactly the question a sender asks about a
/// request that went nowhere. Unpaid, the request is invisible to travellers,
/// so there is nobody to list.
class _MatchesSection extends ConsumerWidget {
  const _MatchesSection({required this.requestId});

  final int requestId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = L.of(context);
    final account = ref.watch(accountProvider);
    final matches = ref.watch(matchesProvider);

    if (account == null) return const SizedBox.shrink();

    return AsyncView<List<Match>>(
      value: matches,
      onRetry: () => ref.invalidate(matchesProvider),
      loading: () => const SizedBox.shrink(),
      error: (error) => InlineFailure(
        error: error,
        onRetry: () => ref.invalidate(matchesProvider),
      ),
      data: (all) {
        final mine = all
            .where((m) => m.parcelId == requestId)
            .toList(growable: false);
        if (mine.isEmpty) return const SizedBox.shrink();
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SectionHeader(title: l.requestMatchesSection),
            AppRowCard(
              children: [
                for (final match in mine)
                  _MatchRow(match: match, viewerId: account.id),
              ],
            ),
          ],
        );
      },
    );
  }
}

class _MatchRow extends StatelessWidget {
  const _MatchRow({required this.match, required this.viewerId});

  final Match match;
  final int viewerId;

  @override
  Widget build(BuildContext context) {
    final l = L.of(context);
    final offer = match.latestOffer;
    final awaitsMe = match.awaitsViewer(viewerId);
    final name = match.counterpartyName(viewerId);
    final waitingOnTraveler =
        offer != null &&
        offer.status == OfferStatus.pending &&
        !awaitsMe &&
        match.isSender(viewerId);

    final row = AppRow(
      leading: AppAvatar(
        initials: initialsFor(name),
        name: name,
        photo: match.counterpartyPhoto(viewerId),
        size: 40,
      ),
      title: name,
      subtitle: awaitsMe
          ? l.offerAwaitingYou
          : waitingOnTraveler
          ? personSentence(l.parcelStatusWaitingForAnswer(name))
          : offer == null
          ? null
          : offerStatusCopy(context, offer.status).label,
      subtitleColor: awaitsMe
          ? StatusStyle.of(context, StatusTone.action).accent
          : null,
      onTap: () => context.openNegotiation(match.id),
    );
    if (offer == null) return row;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        row,
        Padding(
          padding: const EdgeInsetsDirectional.only(start: 40 + AppSpace.md),
          child: OfferDeadline(offer: offer, viewerId: viewerId, dense: true),
        ),
      ],
    );
  }
}

/// A formatted time, with "Local time in {city}" beneath it when that city's
/// clock is not the phone's.
class _LocalTime extends StatelessWidget {
  const _LocalTime({
    required this.value,
    required this.city,
    required this.differs,
  });

  final String value;
  final String city;
  final bool differs;

  @override
  Widget build(BuildContext context) {
    if (!differs) return Text(value);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        Text(value),
        Text(
          L.of(context).journeyLocalTime(city),
          style: Theme.of(
            context,
          ).textTheme.bodySmall?.copyWith(color: context.colors.textTertiary),
        ),
      ],
    );
  }
}

/// The item photograph, fetched through a signed URL that expires in minutes.
///
/// The URL is asked for when the image is about to be drawn rather than
/// carried on the request payload, because a link that outlives the screen is
/// a link that has stopped working by the time anyone follows it.
class _ItemPhoto extends ConsumerWidget {
  const _ItemPhoto({required this.requestId, required this.mediaId});

  final int requestId;
  final int mediaId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = L.of(context);
    final c = context.colors;
    final url = ref.watch(
      parcelPhotoUrlProvider((requestId: requestId, mediaId: mediaId)),
    );

    return Semantics(
      image: true,
      label: l.requestItemPhoto,
      child: ExcludeSemantics(
        child: ClipRRect(
          borderRadius: AppRadius.rMd,
          child: Container(
            height: 200,
            width: double.infinity,
            color: c.surfaceSunken,
            child: url.when(
              loading: () => const Center(
                child: SizedBox(
                  width: 24,
                  height: 24,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
              ),
              // A photo that will not load is a fact worth stating plainly.
              // Retrying is one tap, because the usual cause is a signed URL
              // that expired while the screen sat open.
              error: (_, _) => Center(
                child: AppButton(
                  label: l.actionRetry,
                  variant: AppButtonVariant.tertiary,
                  icon: Icons.refresh_rounded,
                  expand: false,
                  onPressed: () => ref.invalidate(
                    parcelPhotoUrlProvider((
                      requestId: requestId,
                      mediaId: mediaId,
                    )),
                  ),
                ),
              ),
              // Decoded at the width it is drawn, not at the upload's full
              // resolution: a 2048 px photo is ~12 MB of pixels in memory
              // for a 200 dp strip.
              data: (value) => LayoutBuilder(
                builder: (context, constraints) => Image.network(
                  value,
                  fit: BoxFit.cover,
                  cacheWidth: decodeWidthFor(context, constraints.maxWidth),
                  errorBuilder: (_, _, _) => Center(
                    child: Icon(
                      Icons.image_not_supported_outlined,
                      color: c.textTertiary,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
