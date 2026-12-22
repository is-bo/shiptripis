/// A sender chooses a target. Only a confirmed Boost affects the parcel.
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/app_state.dart';
import '../../app/router.dart';
import '../../core/api/api_exception.dart';
import '../../core/api/error_codes.dart';
import '../../core/format/locale_formats.dart';
import '../../core/money/money.dart';
import '../../data/repositories.dart';
import '../../design/components/feedback.dart';
import '../../design/components/forms.dart';
import '../../design/components/money.dart';
import '../../design/components/navigation.dart';
import '../../design/components/primitives.dart';
import '../../design/components/status.dart';
import '../../design/layout/app_scaffold.dart';
import '../../design/tokens.dart';
import '../../domain/boost.dart';
import '../../domain/payment.dart';
import '../../l10n/app_localizations.dart';
import '../common/payment_result.dart';
import '../common/status_copy.dart';
import 'checkout_section.dart';
import 'request_detail_screen.dart' show requestPricingProvider;

final _boostStateProvider = AsyncNotifierProvider.autoDispose
    .family<_BoostController, BoostState, int>(
      _BoostController.new,
      retry: (_, _) => null,
    );

class _BoostController extends AsyncNotifier<BoostState> {
  _BoostController(this.id);
  final int id;

  @override
  Future<BoostState> build() => ref
      .watch(boostRepositoryProvider)
      .forRequest(id, cancelToken: cancelOnDispose(ref));

  Future<void> quote(int cents) async {
    final result = await ref
        .read(boostRepositoryProvider)
        .setBoost(requestId: id, amountEurCents: cents);
    if (!result.canEdit ||
        !result.isOwner ||
        result.deliveryRequestId != id ||
        result.pendingPayment?.target.minorUnits != cents) {
      throw ApiException(
        kind: ApiFailureKind.malformed,
        code: ApiErrorCode.unknown,
      );
    }
    if (ref.mounted) state = AsyncData(result);
  }
}

class BoostScreen extends ConsumerStatefulWidget {
  const BoostScreen({required this.requestId, super.key});

  final int requestId;

  @override
  ConsumerState<BoostScreen> createState() => _BoostScreenState();
}

class _BoostScreenState extends ConsumerState<BoostScreen> {
  final _amount = TextEditingController();
  bool _busy = false;
  String? _editing;
  String? _error;
  PaymentOrder? _receipt;
  PaymentOrder? _lateOrder;

  @override
  void dispose() {
    _amount.dispose();
    super.dispose();
  }

  void _refresh() {
    refreshVolatileState(ref);
    ref
      ..invalidate(requestPricingProvider(widget.requestId))
      ..invalidate(_boostStateProvider(widget.requestId));
    if (_lateOrder case final late?) {
      ref.invalidate(paymentOrderProvider(late.publicReference));
    }
  }

  Future<void> _review(int cents) async {
    if (_busy) return;
    FocusScope.of(context).unfocus();
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await ref
          .read(_boostStateProvider(widget.requestId).notifier)
          .quote(cents);
      if (!mounted) return;
      _editing = null;
      _amount.clear();
    } on ApiException catch (e) {
      if (!mounted) return;
      if (e.code == ApiErrorCode.checkoutInProgress ||
          e.code == ApiErrorCode.paymentUnderReview) {
        // The server keeps its pending order while payment is under way.
        _editing = null;
        _amount.clear();
        _error = null;
        _refresh();
      } else if (e.kind == ApiFailureKind.malformed ||
          e.code == ApiErrorCode.boostIncreaseRequired ||
          e.code.impliesStaleClientState) {
        _refresh();
        _error = L.of(context).boostRefresh;
      } else {
        AppSnack.failure(context, e);
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  String? _validate(BoostState state, int? cents) {
    if (_amount.text.trim().isEmpty) return null;
    final l = L.of(context);
    if (cents == null) {
      return AppAmountField.hasExcessPrecision(_amount)
          ? l.validationMoneyPrecision
          : l.validationNumberInvalid;
    }
    if (state.isBoosted && cents <= state.boostEur.minorUnits) {
      return l.boostHigherRequired;
    }
    final policy = state.policy;
    final locale = Localizations.localeOf(context);
    if (policy != null) {
      if (cents < policy.minimumBoost.minorUnits) {
        return l.boostAmountBelowMinimum(policy.minimumBoost.format(locale));
      }
      if (cents > policy.maximumBoost.minorUnits) {
        return l.boostAmountAboveMaximum(policy.maximumBoost.format(locale));
      }
    }
    return cents <= 0 ? l.validationNumberInvalid : null;
  }

  @override
  Widget build(BuildContext context) {
    final l = L.of(context);
    final provider = _boostStateProvider(widget.requestId);
    final value = ref.watch(provider);
    final state = value.value;
    final pending = state?.canEdit == true ? state?.pendingPayment : null;
    final reviewing = pending != null && pending.reference != _editing;
    final receipt = _receipt;
    final editable =
        state != null &&
        state.isOwner &&
        state.canEdit &&
        !reviewing &&
        receipt == null;
    final cents = AppAmountField.centsOf(_amount);
    final error = state == null ? null : _validate(state, cents);
    final locked = _busy || value.isLoading || value.hasError;

    return AppScaffold(
      topBar: AppTopBar(
        title: reviewing || receipt != null
            ? l.guestPurposeBoost
            : l.boostSectionTitle,
        showBack: true,
      ),
      body: receipt != null
          ? ListView(
              padding: AppScrollPadding.page(context),
              children: [
                PaymentResultView(
                  content: settledPaymentResult(
                    l: l,
                    locale: Localizations.localeOf(context),
                    order: receipt,
                    justPaid: true,
                    activeBoost:
                        !value.isLoading &&
                            !value.hasError &&
                            state != null &&
                            state.rankingBoostActive &&
                            state.pendingPayment == null
                        ? state.boostEur
                        : null,
                  ),
                  primary: PaymentResultAction(
                    label: l.paymentSuccessViewRequestAction,
                    onPressed: () =>
                        context.leavePaymentForRequest(widget.requestId),
                  ),
                ),
                if (value.hasError)
                  InlineFailure(error: value.error, onRetry: _refresh),
              ],
            )
          : value.hasError ||
                state != null && state.deliveryRequestId != widget.requestId
          ? AppErrorState(error: value.error, onRetry: _refresh)
          : state == null
          ? const SkeletonDetail()
          : reviewing
          ? _BoostCheckout(
              key: ValueKey(pending.reference),
              state: state,
              pending: pending,
              onRefresh: _refresh,
              onPaid: (order) {
                setState(() => _receipt = order);
                _refresh();
              },
              onLateRefund: (order) => setState(() => _lateOrder = order),
              onEdit: () => setState(() {
                _editing = pending.reference;
                _amount.text = pending.target.editableString;
              }),
            )
          : RefreshIndicator(
              onRefresh: () async {
                if (!_busy) _refresh();
              },
              child: _form(state, locked, error, cents),
            ),
      footer: editable
          ? AppButton(
              label: l.boostReview,
              icon: Icons.arrow_forward_rounded,
              isLoading: _busy,
              onPressed: locked || error != null || cents == null
                  ? null
                  : () => _review(cents),
            )
          : null,
    );
  }

  Widget _form(BoostState state, bool locked, String? error, int? cents) {
    final l = L.of(context);
    final locale = Localizations.localeOf(context);
    final text = Theme.of(context).textTheme;
    final economics = state.economics;
    final presets = {500: l.boostPreset5, 1000: l.boostPreset10}
      ..removeWhere(
        (amount, _) =>
            amount <= state.boostEur.minorUnits ||
            amount < (state.policy?.minimumBoost.minorUnits ?? 0) ||
            (state.policy != null &&
                amount > state.policy!.maximumBoost.minorUnits),
      );
    final lateOrder = _lateOrder;
    final currentLateOrder = lateOrder == null
        ? null
        : ref.watch(paymentOrderProvider(lateOrder.publicReference)).value ??
              lateOrder;
    final lateRefund = currentLateOrder == null
        ? null
        : _unappliedRefund(currentLateOrder);
    return ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: AppScrollPadding.pageWithFooter(context),
      children: [
        if (lateRefund != null) ...[
          _lateRefundNotice(context, lateRefund),
          const SizedBox(height: AppSpace.md),
        ],
        if (state.isBoosted) ...[
          if (state.rankingBoostActive) ...[
            InfoNotice(
              message: l.boostCurrentActive(state.boostEur.format(locale)),
              tone: StatusTone.good,
              icon: Icons.rocket_launch_rounded,
            ),
            const SizedBox(height: AppSpace.md),
          ],
          if (economics != null)
            MoneyBreakdown(
              title: l.boostBreakdownTitle,
              lines: [
                MoneyLine(
                  label: l.boostTravelerBonusLabel,
                  amount: economics.travelerBonus,
                ),
                MoneyLine(
                  label: l.moneyBoostFee,
                  amount: economics.platformFee,
                ),
                MoneyLine.total(
                  label: l.boostYourCostLabel,
                  amount: economics.senderCost,
                ),
              ],
            ),
          const SizedBox(height: AppSpace.md),
          Text(l.boostAddsOnTop, style: text.bodyMedium),
          const SizedBox(height: AppSpace.md),
        ],
        Text(l.boostExplainer, style: text.bodyLarge),
        const SizedBox(height: AppSpace.sm),
        Text(
          l.boostCompatibilityNote,
          style: text.bodySmall?.copyWith(color: context.colors.textSecondary),
        ),
        const SizedBox(height: AppSpace.lg),
        if (!state.canEdit || !state.isOwner)
          InfoNotice(
            message: l.boostNotEditable,
            tone: StatusTone.waiting,
            icon: Icons.lock_outline_rounded,
          )
        else ...[
          if (presets.isNotEmpty) ...[
            Wrap(
              spacing: AppSpace.sm,
              children: [
                for (final preset in presets.entries)
                  ChoiceChip(
                    label: Text(preset.value),
                    selected: cents == preset.key,
                    onSelected: locked
                        ? null
                        : (_) => setState(() {
                            _amount.text = Money.eurCents(
                              preset.key,
                            ).editableString;
                            _error = null;
                          }),
                  ),
              ],
            ),
            const SizedBox(height: AppSpace.sm),
          ],
          AppAmountField(
            label: l.boostCustomAmountLabel,
            controller: _amount,
            enabled: !locked,
            errorText: error ?? _error,
            onChanged: (_) => setState(() => _error = null),
          ),
          const SizedBox(height: AppSpace.lg),
          InfoNotice(
            message: l.boostPayFirst,
            icon: Icons.lock_outline_rounded,
          ),
          const SizedBox(height: AppSpace.sm),
          Text(l.boostRefund, style: text.bodyMedium),
        ],
        if (state.history.isNotEmpty) ...[
          const SizedBox(height: AppSpace.lg),
          SectionHeader(title: l.boostHistoryTitle),
          for (final ev in state.history) ...[
            AppCard(
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          _historyReason(l, ev.reason),
                          style: Theme.of(context).textTheme.bodyMedium,
                        ),
                        const SizedBox(height: AppSpace.xs),
                        Text(
                          LocaleFormats.fullDate(
                            Localizations.localeOf(context),
                            ev.createdAt,
                          ),
                          style: Theme.of(context).textTheme.bodySmall
                              ?.copyWith(color: context.colors.textTertiary),
                        ),
                      ],
                    ),
                  ),
                  Text(
                    ev.amount.format(locale),
                    style: Theme.of(context).textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: AppSpace.xs),
          ],
        ],
      ],
    );
  }
}

class _BoostCheckout extends ConsumerStatefulWidget {
  const _BoostCheckout({
    required this.state,
    required this.pending,
    required this.onRefresh,
    required this.onPaid,
    required this.onLateRefund,
    required this.onEdit,
    super.key,
  });
  final BoostState state;
  final PendingBoost pending;
  final VoidCallback onRefresh;
  final ValueChanged<PaymentOrder> onPaid;
  final ValueChanged<PaymentOrder> onLateRefund;
  final VoidCallback onEdit;

  @override
  ConsumerState<_BoostCheckout> createState() => _BoostCheckoutState();
}

class _BoostCheckoutState extends ConsumerState<_BoostCheckout> {
  bool _showingResult = false;
  bool _closed = false;

  void _onClosed(PaymentOrder order) {
    if (_closed || order.status.isCollectable || !_matches(order)) return;
    _closed = true;
    if (order.status.isSettled) {
      widget.onPaid(order);
    } else {
      if (_unappliedRefund(order) != null) widget.onLateRefund(order);
      widget.onRefresh();
    }
  }

  bool _matches(PaymentOrder order) =>
      order.purpose == PaymentPurpose.boost &&
      order.publicReference == widget.pending.reference &&
      order.deliveryRequestId == widget.state.deliveryRequestId &&
      order.amount == widget.pending.cost;

  void _reload() {
    ref.invalidate(paymentOrderProvider(widget.pending.reference));
    widget.onRefresh();
  }

  @override
  Widget build(BuildContext context) {
    final l = L.of(context);
    final quote = widget.pending;
    final provider = paymentOrderProvider(quote.reference);
    final order = ref.watch(provider);
    final state = widget.state;
    final locale = Localizations.localeOf(context);
    ref.listen(provider, (_, after) {
      // The order can close before CheckoutSection even mounts.
      if (after.asData?.value case final order?) _onClosed(order);
    });

    return SingleChildScrollView(
      padding: AppScrollPadding.page(context),
      child: AsyncView<PaymentOrder>(
        value: order,
        onRetry: () => ref.invalidate(provider),
        loading: () => const SkeletonDetail(),
        data: (order) {
          if (!_matches(order) ||
              order.providers.any(
                (p) =>
                    p.available &&
                    (p.paymentCurrency != quote.currency ||
                        p.settlementAmount == null),
              )) {
            return InfoNotice(
              message: l.boostRefresh,
              tone: StatusTone.waiting,
              actionLabel: l.actionRefresh,
              onAction: _reload,
            );
          }
          if (!order.status.isCollectable) {
            final refund = _unappliedRefund(order);
            if (refund != null) {
              return _lateRefundNotice(context, refund, onRefresh: _reload);
            }
            final copy = paymentOrderStatusCopy(context, order.status);
            return InfoNotice(
              title: copy.label,
              tone: copy.tone,
              icon: copy.icon,
              message: l.boostRefresh,
              actionLabel: l.actionRefresh,
              onAction: _reload,
            );
          }
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (_showingResult)
                const SizedBox.shrink()
              else
                Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (state.rankingBoostActive) ...[
                      Text(l.boostCurrentActive(state.boostEur.format(locale))),
                      const SizedBox(height: AppSpace.sm),
                    ],
                    MoneyBreakdown(
                      lines: [
                        MoneyLine(
                          label: state.isBoosted
                              ? l.boostIncrease
                              : l.moneyBoostBonus,
                          amount: quote.increase,
                        ),
                        MoneyLine(label: l.moneyBoostFee, amount: quote.fee),
                        MoneyLine.total(
                          label: l.boostCharge,
                          amount: quote.cost,
                        ),
                      ],
                    ),
                    const SizedBox(height: AppSpace.md),
                    MoneyBreakdown(
                      lines: [
                        MoneyLine(
                          label: l.boostQuoteTitle,
                          amount: quote.target,
                        ),
                        MoneyLine(
                          label: l.moneyTravelerReceives,
                          amount: quote.travelerTotal,
                        ),
                      ],
                    ),
                    const SizedBox(height: AppSpace.sm),
                    Text(l.boostPayFirst),
                    const SizedBox(height: AppSpace.md),
                  ],
                ),
              CheckoutSection(
                key: ValueKey(quote.reference),
                orderReference: quote.reference,
                onSettled: () => _onClosed(ref.read(provider).requireValue),
                editAction: state.canEdit
                    ? PaymentResultAction(
                        label: l.boostChangeQuote,
                        onPressed: widget.onEdit,
                      )
                    : null,
                onPhaseChanged: (phase) =>
                    setState(() => _showingResult = phase.showsResult),
                exitAction: PaymentResultAction(
                  label: l.paymentSuccessViewRequestAction,
                  onPressed: () =>
                      context.leavePaymentForRequest(state.deliveryRequestId),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

/// Returns the unapplied-payment refund to show when the server reports one
/// that is pending, processing or succeeded. Failed refunds are omitted so the
/// screen never claims money is coming back when it did not.
PaymentRefund? _unappliedRefund(PaymentOrder order) {
  PaymentRefund? pending;
  for (final refund in order.refunds) {
    if (refund.reason != 'unapplied_payment') continue;
    if (refund.status == PaymentRefundStatus.succeeded) return refund;
    if (refund.status == PaymentRefundStatus.pending ||
        refund.status == PaymentRefundStatus.processing) {
      pending ??= refund;
    }
  }
  return pending;
}

InfoNotice _lateRefundNotice(
  BuildContext context,
  PaymentRefund refund, {
  VoidCallback? onRefresh,
}) {
  final l = L.of(context);
  final done = refund.status == PaymentRefundStatus.succeeded;
  return InfoNotice(
    title: done ? l.paymentStatusRefunded : l.paymentStatusRefundPending,
    tone: done ? StatusTone.neutral : StatusTone.waiting,
    icon: done ? Icons.undo_rounded : Icons.sync_rounded,
    message: done ? l.boostLateRefunded : l.boostLateRefundPending,
    actionLabel: onRefresh == null ? null : l.actionRefresh,
    onAction: onRefresh,
  );
}

/// A `BoostIntentHistoryEvent.reason` as a sentence.
///
/// The wire carries `sender_increased`, `frozen_into_deal` and friends, and the
/// screen used to print those verbatim. An unrecognised future code degrades to
/// "Boost updated" rather than leaking the enum onto a sender's screen.
String _historyReason(L l, String reason) => switch (reason) {
  'sender_set' => l.boostHistoryReasonSenderSet,
  'sender_increased' => l.boostHistoryReasonSenderIncreased,
  'frozen_into_deal' => l.boostHistoryReasonFrozen,
  'consumed_by_funding' => l.boostHistoryReasonConsumed,
  'released_with_reservation' => l.boostHistoryReasonReleased,
  'request_closed' => l.boostHistoryReasonRequestClosed,
  _ => l.boostHistoryReasonOther,
};
