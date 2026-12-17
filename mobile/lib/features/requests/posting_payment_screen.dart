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
import '../../design/components/feedback.dart';
import '../../design/components/money.dart';
import '../../design/components/navigation.dart';
import '../../design/components/primitives.dart';
import '../../design/components/route.dart';
import '../../design/components/status.dart';
import '../../design/layout/app_scaffold.dart';
import '../../design/tokens.dart';
import '../../domain/delivery_request.dart';
import '../../domain/payment.dart';
import '../../domain/pricing.dart';
import '../../l10n/app_localizations.dart';
import '../common/payment_result.dart';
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
    final request = settled
        ? ref.watch(requestDetailProvider(widget.requestId)).asData?.value
        : null;

    return AppScaffold(
      topBar: AppTopBar(title: l.postingPaymentTitle, showBack: true),
      body: AsyncView<PostingPaymentState>(
        value: payment,
        onRetry: () => ref.invalidate(postingPaymentProvider(widget.requestId)),
        loading: () => ListView(
          padding: AppScrollPadding.page(context),
          children: const [SkeletonDetail()],
        ),
        data: (state) {
          if (order == null) return _body(context, l, state);
          return AsyncView<PaymentOrder>(
            value: order,
            onRetry: () => ref.invalidate(paymentOrderProvider(reference!)),
            loading: () => ListView(
              padding: AppScrollPadding.page(context),
              children: const [SkeletonDetail()],
            ),
            data: (order) => order.status.isSettled
                ? _paid(context, l, order, request)
                : _outstanding(context, l, order, state.price),
          );
        },
      ),
    );
  }

  Widget _body(BuildContext context, L l, PostingPaymentState state) {
    if (state.requestStatusRaw == 'cancelled' ||
        state.requestStatusRaw == 'expired') {
      return ListView(
        padding: AppScrollPadding.page(context),
        children: [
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
  ) {
    final due = order.outstanding ?? price?.senderTotal ?? order.amount;
    final summary = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (due != null) ...[
          MoneyHero(
            amount: due,
            label: l.postingPaymentTotal,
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

    return ListView(
      padding: AppScrollPadding.page(context),
      children: [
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
    );
  }

  Widget _paid(
    BuildContext context,
    L l,
    PaymentOrder order,
    DeliveryRequest? request,
  ) {
    final locale = Localizations.localeOf(context);
    // The route is the request's own two canonical places (J7B), and only when
    // both are recorded. Nothing is assembled from other data.
    final route = request != null && requestHasRoute(request)
        ? [
            InlineRouteStop(label: requestPickupLabel(l, request)),
            InlineRouteStop(label: requestDeliveryLabel(l, request)),
          ]
        : null;
    return ListView(
      padding: AppScrollPadding.page(context),
      children: [
        PaymentResultView(
          content: settledPaymentResult(
            l: l,
            locale: locale,
            order: order,
            justPaid: _sawOutstanding,
            // Published is the request's own status, not an inference from the
            // payment: a request cancelled meanwhile is not "now published".
            requestPublished: request?.status == RequestStatus.open,
          ),
          routeStops: route,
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
}
