/// The posting payment.
///
/// A request is created unpublished and paid for in full before posting. Until
/// the payment settles, no traveler sees the parcel, and a sender who does not
/// understand that will sit waiting for offers that were never going to come.
///
/// The full price is paid now: it covers the delivery when a traveler accepts,
/// and it is refunded in full if nobody takes the parcel or the sender cancels
/// before a traveler accepts.
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/app_state.dart';
import '../../app/router.dart';
import '../../core/money/money.dart';
import '../../design/components/feedback.dart';
import '../../design/components/money.dart';
import '../../design/components/navigation.dart';
import '../../design/components/primitives.dart';
import '../../design/components/status.dart';
import '../../design/layout/app_scaffold.dart';
import '../../design/tokens.dart';
import '../../domain/delivery_request.dart';
import '../../domain/payment.dart';
import '../../domain/pricing.dart';
import '../../l10n/app_localizations.dart';
import '../common/next_step.dart' show Perspective;
import '../common/parcel_context.dart';
import '../common/payment_result.dart';
import '../common/status_copy.dart';
import '../home/setup_prompt.dart';
import 'checkout_section.dart';
import 'request_detail_screen.dart' show requestPricingProvider;
import 'request_labels.dart';

class PostingPaymentScreen extends ConsumerStatefulWidget {
  const PostingPaymentScreen({required this.requestId, super.key});

  final int requestId;

  @override
  ConsumerState<PostingPaymentScreen> createState() =>
      _PostingPaymentScreenState();
}

class _PostingPaymentScreenState extends ConsumerState<PostingPaymentScreen> {
  /// Whether this screen has shown the payment still owed. A payment that
  /// settles while the sender watches is "Payment received"; one that was
  /// already settled when they arrived is "already complete".
  bool _sawOutstanding = false;

  /// The checkout is showing a result (checking, failed, cancelled), so the
  /// "what you pay" summary above it steps aside.
  bool _checkoutShowsResult = false;

  void _onCheckoutPhase(CheckoutPhase phase) {
    final showing = phase.showsResult;
    if (!mounted || showing == _checkoutShowsResult) return;
    setState(() => _checkoutShowsResult = showing);
  }

  void _onSettled() {
    if (!mounted) return;
    refreshVolatileState(ref);
    ref
      ..invalidate(postingPaymentProvider(widget.requestId))
      ..invalidate(requestPricingProvider(widget.requestId));
  }

  void _leaveForRequest() {
    refreshVolatileState(ref);
    ref
      ..invalidate(postingPaymentProvider(widget.requestId))
      ..invalidate(requestPricingProvider(widget.requestId));
    context.leavePaymentForRequest(widget.requestId);
  }

  @override
  Widget build(BuildContext context) {
    final l = L.of(context);
    final payment = ref.watch(postingPaymentProvider(widget.requestId));
    final reference = payment.value?.order?.publicReference;
    final order = reference == null
        ? null
        : ref.watch(paymentOrderProvider(reference));
    final settled = order?.value?.status.isSettled ?? false;
    if (order?.value?.status.isCollectable ?? false) _sawOutstanding = true;
    final request = ref
        .watch(requestDetailProvider(widget.requestId))
        .asData
        ?.value;
    final published = settled && request?.status == RequestStatus.open;
    final awaitingApproval =
        settled &&
        request?.status == RequestStatus.pendingApproval &&
        ((order?.value?.requiresApproval ?? false) ||
            (request?.requiresApproval ?? false));

    return AppScaffold(
      topBar: AppTopBar(
        title: published
            ? l.requestOpenTitle
            : awaitingApproval
            ? l.parcelAwaitingApproval
            : l.postingPaymentTitle,
        showBack: true,
      ),
      body: AsyncView<PostingPaymentState>(
        value: payment,
        onRetry: () => ref.invalidate(postingPaymentProvider(widget.requestId)),
        loading: () => ListView(
          padding: AppScrollPadding.page(context),
          children: const [SkeletonDetail()],
        ),
        data: (state) {
          if (order == null) return _body(context, l, state, request);
          return AsyncView<PaymentOrder>(
            value: order,
            onRetry: () => ref.invalidate(paymentOrderProvider(reference!)),
            loading: () => ListView(
              padding: AppScrollPadding.page(context),
              children: const [SkeletonDetail()],
            ),
            data: (order) {
              if (order.status.isSettled) {
                return _paid(context, l, order, request);
              }
              if (state.requestStatusRaw == 'expired') {
                return _notice(
                  context,
                  l,
                  request,
                  title: l.paymentExpiredTitle,
                  message: l.paymentExpiredBody,
                  tone: StatusTone.neutral,
                  icon: Icons.timer_off_rounded,
                );
              }
              if (order.status == PaymentOrderStatus.refundPending) {
                final rejected = request?.status == RequestStatus.rejected;
                return _notice(
                  context,
                  l,
                  request,
                  title: rejected
                      ? l.parcelRefundPending
                      : l.paymentStatusRefundPending,
                  message: l.paymentRefundPendingBody,
                  tone: StatusTone.waiting,
                  icon: Icons.sync_rounded,
                  amount: order.refunded,
                  amountLabel: l.moneyRefundToYou,
                );
              }
              if (order.status == PaymentOrderStatus.refunded ||
                  order.status == PaymentOrderStatus.partiallyRefunded) {
                final copy = paymentOrderStatusCopy(context, order.status);
                final rejected = request?.status == RequestStatus.rejected;
                return _notice(
                  context,
                  l,
                  request,
                  title: rejected && order.status == PaymentOrderStatus.refunded
                      ? l.parcelRefunded
                      : copy.label,
                  message: l.paymentRefundedBody,
                  tone: copy.tone,
                  icon: copy.icon,
                  amount: order.refunded,
                  amountLabel: l.moneyRefundToYou,
                );
              }
              if (state.requestStatusRaw == 'cancelled' ||
                  order.status == PaymentOrderStatus.cancelled) {
                return _notice(
                  context,
                  l,
                  request,
                  title: l.paymentOrderClosedTitle,
                  message: l.paymentOrderClosedBody,
                  tone: StatusTone.neutral,
                  icon: Icons.lock_outline_rounded,
                );
              }
              return _outstanding(context, l, order, state.price, request);
            },
          );
        },
      ),
    );
  }

  Widget _header(BuildContext context, L l, DeliveryRequest? request) {
    if (request == null) return const SizedBox.shrink();
    final hasRoute = requestHasRoute(request);
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpace.lg),
      child: ParcelContextHeader(
        compact: true,
        perspective: Perspective.sending,
        title: requestTitleLabel(context, l, request),
        category: request.category,
        fromLabel: hasRoute ? requestPickupLabel(l, request) : null,
        toLabel: hasRoute ? requestDeliveryLabel(l, request) : null,
        routeMissingLabel: hasRoute ? null : l.requestRouteNotRecorded,
        weightKg: request.actualWeightKg,
        trackingNumber: request.trackingNumber,
      ),
    );
  }

  Widget _notice(
    BuildContext context,
    L l,
    DeliveryRequest? request, {
    required String title,
    required String message,
    required StatusTone tone,
    required IconData icon,
    Money? amount,
    String? amountLabel,
  }) {
    return ListView(
      padding: AppScrollPadding.page(context),
      children: [
        _header(context, l, request),
        InfoNotice(title: title, message: message, tone: tone, icon: icon),
        if (amount != null && amount.isPositive) ...[
          const SizedBox(height: AppSpace.lg),
          AppCard(
            child: MoneyHero(amount: amount, label: amountLabel ?? title),
          ),
        ],
      ],
    );
  }

  Widget _body(
    BuildContext context,
    L l,
    PostingPaymentState state,
    DeliveryRequest? request,
  ) {
    if (state.requestStatusRaw == 'expired') {
      return _notice(
        context,
        l,
        request,
        title: l.paymentExpiredTitle,
        message: l.paymentExpiredBody,
        tone: StatusTone.neutral,
        icon: Icons.timer_off_rounded,
      );
    }
    if (state.requestStatusRaw == 'cancelled') {
      return ListView(
        padding: AppScrollPadding.page(context),
        children: [
          _header(context, l, request),
          AppEmptyState(
            title: l.paymentOrderClosedTitle,
            body: l.paymentOrderClosedBody,
            icon: Icons.lock_outline_rounded,
          ),
        ],
      );
    }
    return ListView(
      padding: AppScrollPadding.page(context),
      children: [
        _header(context, l, request),
        AppEmptyState(
          title: l.postingPaymentNoneTitle,
          body: l.postingPaymentNoneBody,
          icon: Icons.check_circle_outline_rounded,
          actionLabel: l.actionGoBack,
          onAction: () => context.pop(),
        ),
      ],
    );
  }

  Widget _outstanding(
    BuildContext context,
    L l,
    PaymentOrder order,
    PostingPrice? price,
    DeliveryRequest? request,
  ) {
    final due = order.outstanding ?? price?.senderTotal ?? order.amount;
    final needsApproval =
        (price?.requiresApproval ?? false) ||
        order.requiresApproval ||
        (request?.requiresApproval ?? false);
    final summary = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (needsApproval) ...[
          InfoNotice(
            message: l.parcelApprovalNotice,
            tone: StatusTone.progress,
            icon: Icons.fact_check_outlined,
          ),
          const SizedBox(height: AppSpace.lg),
        ],
        if (due != null) ...[
          MoneyHero(
            amount: due,
            label: l.moneyRemainingToPay,
            tone: StatusTone.action,
          ),
          const SizedBox(height: AppSpace.lg),
        ],
        if (price != null) ...[
          MoneyBreakdown(
            title: l.moneyBreakdownTitle,
            lines: [
              MoneyLine(
                label: l.moneyTravelerReceives,
                amount: price.travelerReward,
              ),
              MoneyLine(label: l.moneyPlatformFee, amount: price.platformFee),
              MoneyLine.total(label: l.moneyYouPay, amount: price.senderTotal),
              if (order.paid != null)
                MoneyLine(
                  label: l.paymentSummaryAlreadyPaid,
                  amount: order.paid!,
                ),
              if (order.outstanding != null)
                MoneyLine.total(
                  label: l.moneyRemainingToPay,
                  amount: order.outstanding!,
                ),
            ],
          ),
          const SizedBox(height: AppSpace.lg),
        ],
        InfoNotice(
          message: l.postingPaymentFullPriceNote,
          icon: Icons.undo_rounded,
        ),
        const SizedBox(height: AppSpace.lg),
      ],
    );

    return SingleChildScrollView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: AppScrollPadding.page(context),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _header(context, l, request),
          // The summary steps aside while a result shows, but keeps its slot so
          // the checkout below is never rebuilt mid-payment.
          if (_checkoutShowsResult) const SizedBox.shrink() else summary,
          CheckoutSection(
            key: ValueKey(order.publicReference),
            orderReference: order.publicReference,
            onSettled: _onSettled,
            onPhaseChanged: _onCheckoutPhase,
            exitAction: PaymentResultAction(
              label: l.paymentSuccessViewRequestAction,
              onPressed: _leaveForRequest,
            ),
          ),
        ],
      ),
    );
  }

  Widget _paid(
    BuildContext context,
    L l,
    PaymentOrder order,
    DeliveryRequest? request,
  ) {
    final locale = Localizations.localeOf(context);
    if (request?.status == RequestStatus.open) {
      return _published(context, l, request);
    }
    if (request?.status == RequestStatus.pendingApproval &&
        (order.requiresApproval || (request?.requiresApproval ?? false))) {
      return _awaitingApproval(context, l, request);
    }
    // The server has not confirmed publication yet. Never announce it early.
    return ListView(
      padding: AppScrollPadding.page(context),
      children: [
        _header(context, l, request),
        PaymentResultView(
          content: settledPaymentResult(
            l: l,
            locale: locale,
            order: order,
            justPaid: _sawOutstanding,
            // Published is the request's own status, not an inference from the
            // payment: a request cancelled meanwhile is not "now published".
            requestPublished: false,
          ),
          primary: PaymentResultAction(
            label: l.paymentSuccessViewRequestAction,
            icon: Icons.arrow_forward_rounded,
            onPressed: _leaveForRequest,
          ),
          secondary: PaymentResultAction(
            label: l.payResultBackHome,
            onPressed: () {
              refreshVolatileState(ref);
              context.goHome();
            },
          ),
        ),
      ],
    );
  }

  /// The server has settled the payment and holds the request for staff
  /// review: paid, not yet published.
  Widget _awaitingApproval(
    BuildContext context,
    L l,
    DeliveryRequest? request,
  ) {
    final text = Theme.of(context).textTheme;
    final c = context.colors;
    return ListView(
      padding: AppScrollPadding.page(context),
      children: [
        _header(context, l, request),
        const SizedBox(height: AppSpace.lg),
        const Center(
          child: PaymentResultMark(kind: PaymentResultKind.received),
        ),
        const SizedBox(height: AppSpace.lg),
        Semantics(
          header: true,
          liveRegion: true,
          child: Text(
            l.guestPaidTitle,
            textAlign: TextAlign.center,
            style: text.headlineMedium,
          ),
        ),
        const SizedBox(height: AppSpace.sm),
        Text(
          l.parcelApprovalPostPaymentBody,
          textAlign: TextAlign.center,
          style: text.bodyLarge?.copyWith(color: c.textSecondary),
        ),
        const SizedBox(height: AppSpace.xxl),
        AppButton(
          label: l.publishedViewParcelAction,
          icon: Icons.inventory_2_outlined,
          onPressed: () => context.openRequest(widget.requestId),
        ),
      ],
    );
  }

  /// The server has settled the payment and the request is open: the parcel
  /// is published. The payment page is gone; this takes its place.
  Widget _published(BuildContext context, L l, DeliveryRequest? request) {
    final text = Theme.of(context).textTheme;
    final c = context.colors;
    return ListView(
      padding: AppScrollPadding.page(context),
      children: [
        _header(context, l, request),
        const SizedBox(height: AppSpace.lg),
        const Center(
          child: PaymentResultMark(kind: PaymentResultKind.received),
        ),
        const SizedBox(height: AppSpace.lg),
        Semantics(
          header: true,
          liveRegion: true,
          child: Text(
            l.publishedTitle,
            textAlign: TextAlign.center,
            style: text.headlineMedium,
          ),
        ),
        const SizedBox(height: AppSpace.sm),
        Text(
          l.publishedBody,
          textAlign: TextAlign.center,
          style: text.bodyLarge?.copyWith(color: c.textSecondary),
        ),
        const SizedBox(height: AppSpace.xxl),
        AppButton(
          label: l.requestFindTravelers,
          icon: Icons.person_search_outlined,
          onPressed: () => context.openDiscovery(widget.requestId),
        ),
        const SizedBox(height: AppSpace.sm),
        AppButton(
          label: l.publishedViewParcelAction,
          icon: Icons.inventory_2_outlined,
          variant: AppButtonVariant.secondary,
          onPressed: () => context.openRequest(widget.requestId),
        ),
        if (request != null) PublishedRoutePrompt.parcel(request: request),
      ],
    );
  }
}
