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
import '../../core/money/local_prices.dart';
import '../../core/money/money.dart';
import '../../design/components/feedback.dart';
import '../../design/components/money.dart';
import '../../design/components/navigation.dart';
import '../../design/components/primitives.dart';
import '../../design/components/status.dart';
import '../../design/icons.dart';
import '../../design/layout/app_scaffold.dart';
import '../../design/tokens.dart';
import '../../domain/delivery_request.dart';
import '../../domain/payment.dart';
import '../../domain/pricing.dart';
import '../../l10n/app_localizations.dart';
import '../common/next_step.dart' show Perspective;
import '../common/parcel_context.dart';
import '../common/parcel_moment.dart';
import '../common/payment_money.dart';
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
        // The page that asks for money opens with the sum itself.
        // The page that says it is done opens with the parcel.
        showTitle:
            !published &&
            !awaitingApproval &&
            !(order?.value?.status.isCollectable ?? false),
        showBack: true,
      ),
      footer: published
          ? Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                AppButton(
                  label: l.requestFindTraveler,
                  onPressed: () => context.openDiscovery(widget.requestId),
                ),
                AppButton(
                  label: l.publishedViewParcelAction,
                  variant: AppButtonVariant.tertiary,
                  onPressed: () => context.openRequest(widget.requestId),
                ),
              ],
            )
          : awaitingApproval
          ? AppButton(
              label: l.publishedViewParcelAction,
              onPressed: () => context.openRequest(widget.requestId),
            )
          : null,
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
                  charged: chargedRefundOf(order),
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
                  charged: chargedRefundOf(order),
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
      padding: const EdgeInsets.only(bottom: AppSpace.md),
      child: ParcelContextHeader(
        compact: true,
        perspective: Perspective.sending,
        title: requestTitleLabel(context, l, request),
        category: request.category,
        fromLabel: hasRoute ? requestPickupLabel(l, request) : null,
        toLabel: hasRoute ? requestDeliveryLabel(l, request) : null,
        routeMissingLabel: hasRoute ? null : l.requestRouteNotRecorded,
        weightKg: request.actualWeightKg,
        requestId: request.id,
        photoMediaId: request.itemPhotoMediaId,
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
    Money? charged,
    String? amountLabel,
  }) {
    return ListView(
      padding: AppScrollPadding.page(context),
      children: [
        _header(context, l, request),
        InfoNotice(title: title, message: message, tone: tone, icon: icon),
        if (amount != null && amount.isPositive) ...[
          const SizedBox(height: AppSpace.lg),
          MoneyHero.exact(
            amount: amount,
            charged: charged,
            label: amountLabel ?? title,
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
    final partly = order.paid?.isPositive ?? false;
    final needsApproval =
        (price?.requiresApproval ?? false) ||
        order.requiresApproval ||
        (request?.requiresApproval ?? false);
    return CheckoutSection(
      key: ValueKey(order.publicReference),
      orderReference: order.publicReference,
      onSettled: _onSettled,
      exitAction: PaymentResultAction(
        label: l.paymentSuccessViewRequestAction,
        onPressed: _leaveForRequest,
      ),
      header: _header(context, l, request),
      summary: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (due != null) ...[
            PaymentAmountHero(
              amount: due,
              label: partly ? l.moneyRemainingToPay : l.moneyYouPay,
            ),
            const SizedBox(height: AppSpace.md),
          ],
          _header(context, l, request),
          // Only an order that already took money has paid vs remaining to show.
          if (partly) ...[
            MoneyBreakdown(
              side: MoneySide.pays,
              lines: [
                if (price?.senderTotal ?? order.amount case final total?)
                  MoneyLine(label: l.moneyYouPay, amount: total),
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
            const SizedBox(height: AppSpace.md),
          ],
          if (needsApproval) ...[
            InfoNotice(
              message: l.parcelApprovalNotice,
              tone: StatusTone.progress,
              icon: Icons.fact_check_outlined,
            ),
            const SizedBox(height: AppSpace.md),
          ],
          const _HowItIsHeld(),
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
      return _done(
        context,
        order,
        request,
        title: l.publishedTitle,
        body: l.publishedBody,
        then: PublishedRoutePrompt.parcel(request: request!),
      );
    }
    if (request?.status == RequestStatus.pendingApproval &&
        (order.requiresApproval || (request?.requiresApproval ?? false))) {
      return _done(
        context,
        order,
        request,
        title: l.guestPaidTitle,
        body: l.parcelApprovalPostPaymentBody,
      );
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

  /// The server has settled the payment: the parcel is posted, or held for
  /// staff review first. The payment page is gone; this takes its place.
  Widget _done(
    BuildContext context,
    PaymentOrder order,
    DeliveryRequest? request, {
    required String title,
    required String body,
    Widget? then,
  }) {
    final l = L.of(context);
    final charged = chargedPaymentOf(order);
    final paid = lastPaymentOf(order) ?? order.paid ?? order.amount;
    return ListView(
      padding: AppScrollPadding.pageWithFooter(context),
      children: [
        ParcelMoment(
          requestId: widget.requestId,
          request: request,
          title: title,
          body: body,
          isDone: true,
        ),
        if (charged != null && paid != null && paid.isPositive) ...[
          MoneyHero.exact(
            amount: paid,
            charged: charged,
            label: l.offerYouPaid,
          ),
          const SizedBox(height: AppSpace.md),
          PaidFullRefundCard(charged: charged),
          const SizedBox(height: AppSpace.md),
        ],
        _header(context, l, request),
        ?then,
      ],
    );
  }
}

/// Where the money is between now and the delivery, in three pictures and two
/// lines.
class _HowItIsHeld extends StatelessWidget {
  const _HowItIsHeld();

  @override
  Widget build(BuildContext context) {
    final l = L.of(context);
    final c = context.colors;
    final text = Theme.of(context).textTheme;
    final steps = [
      (WasslaGlyph.card, l.payStoryYouPay),
      (WasslaGlyph.shield, l.payStoryWeHold),
      (WasslaGlyph.handover, l.payStoryDelivered),
    ];
    return AppCard(
      child: Column(
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (final (i, (glyph, words)) in steps.indexed) ...[
                if (i > 0)
                  Padding(
                    padding: const EdgeInsets.only(top: AppSpace.xs),
                    child: Icon(
                      Icons.arrow_forward_rounded,
                      size: AppIconSize.medium,
                      color: c.hairlineStrong,
                    ),
                  ),
                Expanded(
                  child: Column(
                    children: [
                      WasslaIcon(glyph, size: 28),
                      const SizedBox(height: AppSpace.sm),
                      Text(
                        words,
                        textAlign: TextAlign.center,
                        style: text.labelMedium,
                      ),
                    ],
                  ),
                ),
              ],
            ],
          ),
          const SizedBox(height: AppSpace.md),
          const Divider(),
          const SizedBox(height: AppSpace.md),
          HintLine(text: l.payStoryPaidLater, icon: Icons.schedule_rounded),
          const SizedBox(height: AppSpace.sm),
          HintLine(
            text: l.payStoryRefund,
            icon: Icons.undo_rounded,
            color: c.success,
          ),
        ],
      ),
    );
  }
}
