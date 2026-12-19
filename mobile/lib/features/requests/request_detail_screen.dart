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

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/app_state.dart';
import '../../app/router.dart';
import '../../core/api/api_exception.dart';
import '../../core/api/error_codes.dart';
import '../../core/format/locale_formats.dart';
import '../../core/live/live_updates.dart';
import '../../core/money/money.dart';
import '../../core/session/session.dart';
import '../../core/time/place_clock.dart';
import '../../data/repositories.dart';
import '../../design/components/feedback.dart';
import '../../design/components/images.dart';
import '../../design/components/money.dart';
import '../../design/components/navigation.dart';
import '../../design/components/place.dart';
import '../../design/components/primitives.dart';
import '../../design/components/sheets.dart';
import '../../design/components/status.dart';
import '../../design/layout/app_scaffold.dart';
import '../../design/tokens.dart';
import '../../domain/delivery_request.dart';
import '../../domain/location.dart';
import '../../domain/offer.dart';
import '../../domain/parcel_catalogue.dart';
import '../../domain/payment.dart';
import '../../domain/pricing.dart';
import '../../l10n/app_localizations.dart';
import '../common/formatters.dart';
import '../common/next_step.dart';
import '../common/parcel_context.dart';
import '../common/status_copy.dart';
import '../offers/offer_deadline.dart';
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

    return AppScaffold(
      topBar: AppTopBar(
        title: data == null
            ? l.requestDetailTitle
            : requestTitleLabel(context, l, data),
        showBack: true,
      ),
      body: RefreshIndicator(
        onRefresh: () async {
          ref.invalidate(requestDetailProvider(widget.requestId));
          ref.invalidate(requestPricingProvider(widget.requestId));
        },
        child: AsyncView<DeliveryRequest>(
          value: request,
          onRetry: () {
            ref.invalidate(requestDetailProvider(widget.requestId));
            ref.invalidate(requestPricingProvider(widget.requestId));
          },
          loading: () => ListView(
            padding: AppScrollPadding.page(context),
            children: const [SkeletonDetail()],
          ),
          data: (data) => _body(context, l, data),
        ),
      ),
    );
  }

  Widget _body(BuildContext context, L l, DeliveryRequest request) {
    final locale = Localizations.localeOf(context);
    final pricing = ref.watch(requestPricingProvider(request.id)).asData?.value;
    final deadlinePassed =
        (request.status == RequestStatus.open ||
            request.status == RequestStatus.pendingApproval) &&
        (pricing != null ? pricing.deadlinePassed : request.deadlinePassed);
    final bookedByStatus = switch (request.status) {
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
        if (match.parcelId == request.id && match.hasDeal) {
          dealMatch = match;
          break;
        }
      }
    }
    final booked = bookedByStatus || dealMatch != null;
    final travelerName = dealMatch == null
        ? null
        : _firstName(dealMatch.travelerName);
    final pickup = request.pickupLocation;
    final delivery = request.deliveryLocation;
    final hasRoute = requestHasRoute(request);

    return ListView(
      padding: AppScrollPadding.page(context),
      children: [
        ParcelContextHeader(
          perspective: Perspective.sending,
          title: requestTitleLabel(context, l, request),
          category: request.category,
          fromLabel: hasRoute ? requestPickupLabel(l, request) : null,
          toLabel: hasRoute ? requestDeliveryLabel(l, request) : null,
          routeMissingLabel: hasRoute ? null : l.requestRouteNotRecorded,
          weightKg: request.actualWeightKg,
          counterpartyName: travelerName,
          trackingNumber: request.trackingNumber,
        ),
        const SizedBox(height: AppSpace.lg),

        _RequestStatusCard(
          request: request,
          pricing: pricing,
          deadlinePassed: deadlinePassed,
          booked: booked,
          dealMatch: dealMatch,
          travelerName: travelerName,
          deliveryZone: request.deliveryPlace?.timeZone,
          onExtend: () => _extendDeadline(request),
          onRefund: pricing == null ? null : () => _refund(request, pricing),
        ),

        if (_blockedNotice != null) ...[
          const SizedBox(height: AppSpace.lg),
          InfoNotice(
            title: l.cancelNotAllowedTitle,
            message: _blockedNotice!,
            tone: StatusTone.waiting,
            icon: Icons.info_outline_rounded,
          ),
        ],

        if (request.isTargeted) ...[
          const SizedBox(height: AppSpace.lg),
          InfoNotice(
            message: l.requestTargetedNotice,
            icon: Icons.person_outline_rounded,
          ),
        ],

        if (request.status != RequestStatus.awaitingDeposit &&
            request.status != RequestStatus.pendingApproval &&
            request.status != RequestStatus.rejected &&
            !booked) ...[
          const SizedBox(height: AppSpace.lg),
          _MatchesSection(requestId: request.id),
        ],

        const SizedBox(height: AppSpace.lg),
        ParcelCollapsibleSection(
          title: l.dealParcelDetails,
          child: _ParcelDetails(
            request: request,
            pickup: pickup,
            delivery: delivery,
          ),
        ),
        ParcelCollapsibleSection(
          title: l.requestPriceSection,
          child: _PriceSection(
            request: request,
            pricing: pricing,
            canBoost:
                !booked &&
                !deadlinePassed &&
                request.status == RequestStatus.open,
          ),
        ),
        ParcelCollapsibleSection(
          title: l.requestDatesSection,
          child: _DatesSection(
            request: request,
            pickupZone: request.pickupPlace?.timeZone,
            deliveryZone: request.deliveryPlace?.timeZone,
            locale: locale,
          ),
        ),

        if (request.status.isCancellableAsRequest &&
            (pricing?.actions.canCancel ?? true)) ...[
          const SizedBox(height: AppSpace.md),
          AppButton(
            label: l.requestCancelAction,
            variant: AppButtonVariant.destructive,
            icon: Icons.cancel_outlined,
            isLoading: _cancelling,
            onPressed: () => _cancel(request),
          ),
        ],
      ],
    );
  }
}

class _RequestStatusCard extends StatelessWidget {
  const _RequestStatusCard({
    required this.request,
    required this.pricing,
    required this.deadlinePassed,
    required this.booked,
    required this.dealMatch,
    required this.travelerName,
    required this.deliveryZone,
    required this.onExtend,
    required this.onRefund,
  });

  final DeliveryRequest request;
  final RequestPricing? pricing;
  final bool deadlinePassed;
  final bool booked;
  final Match? dealMatch;
  final String? travelerName;
  final String? deliveryZone;
  final VoidCallback onExtend;
  final VoidCallback? onRefund;

  @override
  Widget build(BuildContext context) {
    final l = L.of(context);
    final locale = Localizations.localeOf(context);
    final text = Theme.of(context).textTheme;
    final baseCopy = requestStatusCopy(context, request.status);
    final needsApproval = pricing?.requiresApproval ?? request.requiresApproval;

    StatusCopy pill = baseCopy;
    String title = baseCopy.label;
    String? explanation;
    Widget? notice;
    Widget? action;
    var tone = baseCopy.tone;

    if (booked) {
      title = travelerName == null
          ? baseCopy.label
          : l.requestBookedWith(travelerName!);
      explanation = l.requestBookedExplain;
      final dealId = dealMatch?.dealId;
      if (dealId != null) {
        action = AppButton(
          label: l.paymentSuccessViewDeliveryAction,
          icon: Icons.arrow_forward_rounded,
          onPressed: () => context.openDeal(dealId),
        );
      }
    } else if (request.status == RequestStatus.awaitingDeposit) {
      title = l.requestNotPublishedTitle;
      explanation = l.requestAwaitingDepositNotice;
      tone = StatusTone.action;
      if (needsApproval) {
        notice = InfoNotice(
          message: l.parcelApprovalNotice,
          tone: StatusTone.progress,
          icon: Icons.fact_check_outlined,
        );
      }
      if (pricing?.actions.canPay != false) {
        action = _PostingPaymentButton(requestId: request.id);
      }
    } else if (request.status == RequestStatus.pendingApproval) {
      title = l.guestPaidTitle;
      explanation = l.parcelApprovalPostPaymentBody;
      tone = StatusTone.waiting;
      if (deadlinePassed && pricing != null) {
        action = AppButton(
          label: l.requestExtendDeadlineAction,
          icon: Icons.event_repeat_rounded,
          onPressed: pricing!.actions.canExtendDeadline ? onExtend : null,
        );
      }
    } else if (request.status == RequestStatus.rejected) {
      final orderStatus = (pricing?.payment?.orderStatus ?? '').toLowerCase();
      if (orderStatus == 'refund_pending') {
        pill = StatusCopy(
          label: l.parcelRefundPending,
          tone: StatusTone.waiting,
          icon: Icons.sync_rounded,
        );
        tone = StatusTone.waiting;
      } else if (orderStatus == 'refunded') {
        pill = StatusCopy(
          label: l.parcelRefunded,
          tone: StatusTone.neutral,
          icon: Icons.undo_rounded,
        );
        tone = StatusTone.neutral;
      }
      title = l.parcelRejectedTitle;
      explanation = l.parcelRejectedBody;
    } else if (deadlinePassed) {
      pill = StatusCopy(
        label: l.parcelStatusDeadlinePassed,
        tone: StatusTone.waiting,
        icon: Icons.timer_off_rounded,
      );
      title = l.requestDeadlinePassedTitle;
      tone = StatusTone.waiting;
      final autoRefundAt = pricing?.autoRefundAt;
      if (autoRefundAt != null) {
        explanation = l.requestDeadlineAutoRefund(
          LocaleFormats.dateTime(locale, autoRefundAt, zone: deliveryZone),
        );
      }
      if (pricing != null) {
        action = Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (pricing!.boost.amount.isPositive) ...[
              Text(l.boostAddsOnTop),
              const SizedBox(height: AppSpace.sm),
              Text(l.boostRefund),
              const SizedBox(height: AppSpace.md),
            ],
            AppButton(
              label: l.requestExtendDeadlineAction,
              icon: Icons.event_repeat_rounded,
              onPressed: pricing!.actions.canExtendDeadline ? onExtend : null,
            ),
            const SizedBox(height: AppSpace.sm),
            AppButton(
              label: l.requestFullRefundAction,
              variant: AppButtonVariant.secondary,
              icon: Icons.undo_rounded,
              onPressed: pricing!.actions.canCancel && onRefund != null
                  ? onRefund
                  : null,
            ),
          ],
        );
      }
    } else if (request.status == RequestStatus.open) {
      title = l.requestOpenTitle;
      explanation = l.requestOpenExplain;
      action = AppButton(
        label: l.requestFindTravelers,
        icon: Icons.travel_explore_rounded,
        onPressed: () => context.openDiscovery(request.id),
      );
    }

    return AppCard(
      accent: tone,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          StatusPill(
            label: pill.label,
            tone: pill.tone,
            icon: pill.icon,
            semanticPrefix: l.a11yStatusPrefix,
          ),
          const SizedBox(height: AppSpace.md),
          Text(
            title,
            style: text.titleLarge?.copyWith(fontWeight: FontWeight.w700),
          ),
          if (explanation != null) ...[
            const SizedBox(height: AppSpace.xs),
            Text(
              explanation,
              style: text.bodyMedium?.copyWith(
                color: context.colors.textSecondary,
              ),
            ),
          ],
          if (notice != null) ...[const SizedBox(height: AppSpace.md), notice],
          if (action != null) ...[const SizedBox(height: AppSpace.lg), action],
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
      icon: Icons.account_balance_wallet_rounded,
      onPressed: () => context.openPostingPayment(requestId),
    );
  }
}

/// One declared product line from the sender's payload: stored labels,
/// quantity, total weight and total value. Envelope lines carry no quantity or
/// weight.
class _ProductLine extends StatelessWidget {
  const _ProductLine({required this.product});

  final ParcelProduct product;

  @override
  Widget build(BuildContext context) {
    final l = L.of(context);
    final locale = Localizations.localeOf(context);
    final text = Theme.of(context).textTheme;
    final name = productSnapshotLabel(locale, product);
    final description = product.description?.trim() ?? '';
    final value = product.totalValueEurCents > 0
        ? Money.eurCents(product.totalValueEurCents)
        : null;

    return Padding(
      padding: const EdgeInsets.only(top: AppSpace.md),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (name.isNotEmpty)
            Text(
              name,
              style: text.titleSmall?.copyWith(fontWeight: FontWeight.w700),
            ),
          if (!product.isEnvelope && description.isNotEmpty) ...[
            const SizedBox(height: AppSpace.xs),
            Text(
              description,
              style: text.bodyMedium?.copyWith(
                color: context.colors.textSecondary,
              ),
            ),
          ],
          if (!product.isEnvelope) ...[
            DetailRow(
              label: l.parcelQuantity,
              value: Text('${product.quantity}'),
            ),
            if (product.totalWeightKg != null)
              DetailRow(
                label: l.parcelLineWeight,
                value: Text(formatWeight(context, product.totalWeightKg)),
              ),
            if (value != null)
              DetailRow(
                label: l.parcelLineValue,
                value: MoneyText(value, semanticPrefix: l.parcelLineValue),
              ),
          ],
        ],
      ),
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
          AppInsetGroup(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  l.parcelProducts,
                  style: text.titleSmall?.copyWith(fontWeight: FontWeight.w700),
                ),
                for (final product in request.products)
                  _ProductLine(product: product),
              ],
            ),
          ),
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
  const _PriceSection({
    required this.request,
    required this.pricing,
    required this.canBoost,
  });

  final DeliveryRequest request;
  final RequestPricing? pricing;
  final bool canBoost;

  @override
  Widget build(BuildContext context) {
    final l = L.of(context);
    final locale = Localizations.localeOf(context);
    final c = context.colors;
    final text = Theme.of(context).textTheme;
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
    final canEditBoost = canBoost && (pricing?.actions.canEditBoost ?? false);

    final children = <Widget>[];
    if (reward != null) {
      children.add(
        AppCard(
          child: MoneyHero(
            amount: reward,
            label: l.requestTravelerReward,
            caption: isBoosted ? null : l.requestFixedPriceCaption,
          ),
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
    if (canBoost && (isBoosted || canEditBoost)) {
      if (children.isNotEmpty) {
        children.add(const SizedBox(height: AppSpace.lg));
      }
      children.add(
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              l.boostSectionTitle,
              style: text.titleSmall?.copyWith(fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: AppSpace.sm),
            AppCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (isBoosted)
                    Text(
                      l.boostCurrentActive(boostAmount.format(locale)),
                      style: text.titleMedium?.copyWith(
                        fontWeight: FontWeight.bold,
                      ),
                    )
                  else
                    Text(l.boostPostPublicationOnly, style: text.bodyMedium),
                  const SizedBox(height: AppSpace.xs),
                  Text(
                    l.boostExplainer,
                    style: text.bodySmall?.copyWith(color: c.textSecondary),
                  ),
                  const SizedBox(height: AppSpace.xs),
                  Text(
                    isBoosted ? l.boostAddsOnTop : l.boostPayFirst,
                    style: text.bodySmall?.copyWith(color: c.textSecondary),
                  ),
                  const SizedBox(height: AppSpace.md),
                  if (canEditBoost)
                    AppButton(
                      label: isBoosted ? l.boostEditAction : l.boostAddAction,
                      variant: isBoosted
                          ? AppButtonVariant.secondary
                          : AppButtonVariant.primary,
                      icon: Icons.rocket_launch_outlined,
                      onPressed: () => context.openBoost(request.id),
                    )
                  else if (isBoosted)
                    Text(
                      l.boostNotEditable,
                      style: text.bodySmall?.copyWith(color: c.textTertiary),
                    ),
                ],
              ),
            ),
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
      loading: () => const SkeletonCardList(count: 1),
      error: (error) => InlineFailure(
        error: error,
        onRetry: () => ref.invalidate(matchesProvider),
      ),
      data: (all) {
        final mine = all
            .where((m) => m.parcelId == requestId)
            .toList(growable: false);

        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SectionHeader(title: l.requestMatchesSection),
            if (mine.isEmpty)
              AppEmptyState(
                title: l.requestNoMatchesYet,
                body: l.discoveryEmptyTravelersBody,
                icon: Icons.handshake_outlined,
                compact: true,
              )
            else
              for (final match in mine) ...[
                _MatchRow(match: match, viewerId: account.id),
                const SizedBox(height: AppSpace.md),
              ],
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
    final c = context.colors;
    final text = Theme.of(context).textTheme;

    final offer = match.latestOffer;
    final awaitsMe = match.awaitsViewer(viewerId);
    final copy = offer == null ? null : offerStatusCopy(context, offer.status);
    final waitingOnTraveler =
        offer != null &&
        offer.status == OfferStatus.pending &&
        !awaitsMe &&
        match.isSender(viewerId);

    return AppCard(
      onTap: () => context.openNegotiation(match.id),
      accent: awaitsMe ? StatusTone.action : null,
      semanticLabel: match.counterpartyName(viewerId),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              AppAvatar(
                initials: initialsFor(match.counterpartyName(viewerId)),
                name: match.counterpartyName(viewerId),
                photo: match.counterpartyPhoto(viewerId),
                size: 32,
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
          if (waitingOnTraveler) ...[
            const SizedBox(height: AppSpace.sm),
            Text(
              l.parcelStatusWaitingForAnswer(match.counterpartyName(viewerId)),
              style: text.bodySmall?.copyWith(color: c.textSecondary),
            ),
          ],
          if (offer != null) ...[
            const SizedBox(height: AppSpace.xs),
            OfferDeadline(offer: offer, viewerId: viewerId, dense: true),
          ],
          if (offer?.senderTotal != null) ...[
            const SizedBox(height: AppSpace.xs),
            Row(
              children: [
                Expanded(
                  child: Text(
                    l.moneyYouPay,
                    style: text.bodySmall?.copyWith(color: c.textSecondary),
                  ),
                ),
                const SizedBox(width: AppSpace.md),
                MoneyText(
                  offer!.senderTotal!,
                  semanticPrefix: l.moneyYouPay,
                  color: c.textSecondary,
                ),
              ],
            ),
          ],
          if (awaitsMe || (copy != null && !waitingOnTraveler)) ...[
            const SizedBox(height: AppSpace.sm),
            Wrap(
              spacing: AppSpace.sm,
              runSpacing: AppSpace.xs,
              children: [
                if (awaitsMe)
                  StatusPill(
                    label: l.offerAwaitingYou,
                    tone: StatusTone.action,
                    icon: Icons.reply_rounded,
                    compact: true,
                  )
                else
                  StatusPill(
                    label: copy!.label,
                    tone: copy.tone,
                    icon: copy.icon,
                    compact: true,
                  ),
              ],
            ),
          ],
        ],
      ),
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
