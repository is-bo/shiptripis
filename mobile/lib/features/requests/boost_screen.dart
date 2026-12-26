/// A sender chooses a target. Only a confirmed Boost affects the parcel.
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/app_state.dart';
import '../../app/router.dart';
import '../../core/api/api_exception.dart';
import '../../core/api/error_codes.dart';
import '../../core/format/locale_formats.dart';
import '../../core/money/local_prices.dart';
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
import '../../design/typography.dart';
import '../../domain/boost.dart';
import '../../domain/payment.dart';
import '../../l10n/app_localizations.dart';
import '../common/details_fold.dart';
import '../common/parcel_moment.dart';
import '../common/payment_money.dart';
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
        .setBoost(requestId: id, senderCostEurCents: cents);
    final pending = result.pendingPayment;
    // The server may charge one cent less than asked (rounding), so accept any
    // pending total strictly above what is already paid and not above `cents`.
    if (!result.canEdit ||
        !result.isOwner ||
        result.deliveryRequestId != id ||
        pending == null ||
        pending.target.minorUnits <= result.senderCost.minorUnits ||
        pending.target.minorUnits > cents) {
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

  /// "Other" was tapped: the amount is typed.
  bool _other = false;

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
    if (state.isBoosted && cents <= state.senderCost.minorUnits) {
      return l.boostHigherRequired;
    }
    final policy = state.policy;
    final locale = Localizations.localeOf(context);
    final next = state.nextSenderCost;
    if (state.isBoosted && next != null && cents < next.minorUnits) {
      return l.boostAmountBelowMinimum(next.format(locale));
    }
    if (policy != null) {
      if (cents < policy.minimumSenderCost.minorUnits) {
        return l.boostAmountBelowMinimum(
          policy.minimumSenderCost.format(locale),
        );
      }
      if (cents > policy.maximumSenderCost.minorUnits) {
        return l.boostAmountAboveMaximum(
          policy.maximumSenderCost.format(locale),
        );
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

    // First in the list only once the server says the Boost is live.
    final isFirst =
        receipt != null &&
        !value.isLoading &&
        !value.hasError &&
        state != null &&
        state.rankingBoostActive &&
        state.pendingPayment == null;

    return AppScaffold(
      topBar: AppTopBar(
        title: reviewing || receipt != null
            ? l.guestPurposeBoost
            : l.boostSectionTitle,
        showTitle: false,
        showBack: true,
      ),
      body: isFirst
          ? _BoostPaid(
              requestId: widget.requestId,
              paid: lastPaymentOf(receipt),
              charged: chargedPaymentOf(receipt),
            )
          : receipt != null
          ? ListView(
              padding: AppScrollPadding.page(context),
              children: [
                PaymentResultView(
                  content: settledPaymentResult(
                    l: l,
                    locale: Localizations.localeOf(context),
                    order: receipt,
                    justPaid: true,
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
      footer: isFirst
          ? AppButton(
              label: l.boostSeeParcel,
              onPressed: () => context.leavePaymentForRequest(widget.requestId),
            )
          : editable
          ? AppButton(
              label: l.boostReview,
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
    final presets = {500: l.boostPreset5, 1000: l.boostPreset10}
      ..removeWhere(
        (amount, _) =>
            amount <= state.senderCost.minorUnits ||
            amount < (state.policy?.minimumSenderCost.minorUnits ?? 0) ||
            (state.policy != null &&
                amount > state.policy!.maximumSenderCost.minorUnits),
      );
    final canEdit = state.canEdit && state.isOwner;
    final other =
        _other ||
        presets.isEmpty ||
        (_amount.text.isNotEmpty && !presets.containsKey(cents));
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
        ParcelMoment(
          requestId: widget.requestId,
          request: ref.watch(requestDetailProvider(widget.requestId)).value,
          title: state.isBoosted ? l.boostRaiseTitle : l.boostAddTitle,
          body: l.boostExplainer,
        ),
        if (lateRefund != null) ...[
          _lateRefundNotice(context, lateRefund),
          const SizedBox(height: AppSpace.md),
        ],
        if (state.rankingBoostActive && state.isBoosted) ...[
          InfoNotice(
            message: l.boostCurrentActive(
              state.senderCost.textFor(context, MoneySide.pays),
            ),
            tone: StatusTone.good,
            icon: Icons.rocket_launch_rounded,
          ),
          const SizedBox(height: AppSpace.md),
        ],
        if (!canEdit)
          InfoNotice(
            message: l.boostNotEditable,
            tone: StatusTone.waiting,
            icon: Icons.lock_outline_rounded,
          )
        else ...[
          if (presets.isNotEmpty)
            Row(
              children: [
                for (final preset in presets.entries) ...[
                  Expanded(
                    child: _AmountTile(
                      label: preset.value,
                      euros: Money.eurCents(preset.key),
                      selected: !other && cents == preset.key,
                      isAmount: true,
                      onTap: locked
                          ? null
                          : () => setState(() {
                              _amount.text = Money.eurCents(
                                preset.key,
                              ).editableString;
                              _other = false;
                              _error = null;
                            }),
                    ),
                  ),
                  const SizedBox(width: AppSpace.md),
                ],
                Expanded(
                  child: _AmountTile(
                    label: l.boostPresetCustom,
                    selected: other,
                    onTap: locked
                        ? null
                        : () => setState(() {
                            if (!other) _amount.clear();
                            _other = true;
                          }),
                  ),
                ),
              ],
            ),
          if (other) ...[
            const SizedBox(height: AppSpace.md),
            AppAmountField(
              label: l.boostCustomAmountLabel,
              controller: _amount,
              enabled: !locked,
              errorText: error ?? _error,
              onChanged: (_) => setState(() {
                _other = true;
                _error = null;
              }),
            ),
            if (cents != null && cents > 0 && error == null)
              if (Money.eurCents(cents).localOf(context, MoneySide.pays)
                  case final local?)
                Padding(
                  padding: const EdgeInsets.only(top: AppSpace.xs),
                  child: Text(
                    l.moneyAbout(local.format(locale)),
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: context.colors.textSecondary,
                    ),
                  ),
                ),
          ] else if (error ?? _error case final problem?) ...[
            const SizedBox(height: AppSpace.md),
            InfoNotice(
              message: problem,
              tone: StatusTone.bad,
              icon: Icons.error_outline_rounded,
            ),
          ],
          const SizedBox(height: AppSpace.lg),
          HintLine(
            text: l.boostOnlyUp,
            icon: Icons.undo_rounded,
            color: context.colors.success,
          ),
          const SizedBox(height: AppSpace.sm),
          HintLine(text: l.boostCompatibilityNote),
        ],
        if (state.isBoosted || state.history.isNotEmpty) ...[
          const SizedBox(height: AppSpace.lg),
          DetailsFold(
            title: l.boostHistoryTitle,
            children: [
              if (state.isBoosted) ...[
                MoneyBreakdown(
                  side: MoneySide.pays,
                  title: l.boostBreakdownTitle,
                  explainer: l.boostAddsOnTop,
                  lines: [
                    MoneyLine.total(
                      label: l.boostYourCostLabel,
                      amount: state.senderCost,
                    ),
                  ],
                ),
                const SizedBox(height: AppSpace.sm),
              ],
              for (final ev in state.history)
                AppRow(
                  title: _historyReason(l, ev.reason),
                  subtitle: LocaleFormats.fullDate(locale, ev.createdAt),
                  trailing: MoneyText(
                    ev.senderCost,
                    side: MoneySide.pays,
                    showEuros: true,
                  ),
                ),
            ],
          ),
        ],
      ],
    );
  }
}

/// One size of bonus.
class _AmountTile extends StatelessWidget {
  const _AmountTile({
    required this.label,
    required this.selected,
    required this.onTap,
    this.euros,
    this.isAmount = false,
  });

  final String label;
  final Money? euros;
  final bool selected;
  final bool isAmount;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final locale = Localizations.localeOf(context);
    final ink = selected ? c.onBrand : c.textPrimary;
    final quiet = selected ? c.onBrand.withValues(alpha: 0.8) : c.textSecondary;
    final local = euros?.localOf(context, MoneySide.pays);
    final localText = local?.format(locale);
    final semantic = localText == null
        ? label
        : L.of(context).a11yMoneyEstimate(localText, label);
    return Semantics(
      button: true,
      selected: selected,
      enabled: onTap != null,
      label: semantic,
      onTap: onTap,
      excludeSemantics: true,
      child: Material(
        color: selected ? c.choice : c.surface,
        shape: RoundedRectangleBorder(
          borderRadius: AppRadius.card,
          side: BorderSide(color: selected ? c.choice : c.hairlineStrong),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: SizedBox(
            height: 76,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: AppSpace.sm),
              child: Center(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: localText == null
                      ? Text(
                          label,
                          style: isAmount
                              ? AppTypography.figure(context, color: ink)
                              : Theme.of(
                                  context,
                                ).textTheme.titleMedium?.copyWith(color: ink),
                        )
                      : Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              localText,
                              style: AppTypography.figure(context, color: ink),
                            ),
                            Text(
                              label,
                              style: AppTypography.money(
                                context,
                                color: quiet,
                                size: AppTypography.label,
                                weight: 400,
                              ),
                            ),
                          ],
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

/// One quiet label with its answer at the end of the line.
class _Fact extends StatelessWidget {
  const _Fact({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return MergeSemantics(
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: AppSpace.md),
        child: Row(
          children: [
            Expanded(
              child: Text(
                label,
                style: text.bodyLarge?.copyWith(
                  color: context.colors.textSecondary,
                ),
              ),
            ),
            const SizedBox(width: AppSpace.md),
            Flexible(
              child: Text(
                value,
                textAlign: TextAlign.end,
                style: text.titleMedium,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The Boost is live: what was paid and what happens if nobody takes the
/// parcel.
class _BoostPaid extends ConsumerWidget {
  const _BoostPaid({required this.requestId, required this.paid, this.charged});

  final int requestId;
  final Money? paid;
  final Money? charged;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = L.of(context);
    final locale = Localizations.localeOf(context);
    return ListView(
      padding: AppScrollPadding.pageWithFooter(context),
      children: [
        ParcelMoment(
          requestId: requestId,
          request: ref.watch(requestDetailProvider(requestId)).value,
          title: l.boostPaidTitle,
          body: l.boostPaidBody,
          isDone: true,
        ),
        if (charged != null && paid != null) ...[
          MoneyHero.exact(
            amount: paid!,
            charged: charged,
            label: l.offerYouPaid,
          ),
          const SizedBox(height: AppSpace.md),
          PaidFullRefundCard(charged: charged!),
        ] else
          AppRowCard(
            children: [
              if (paid case final paid?)
                _Fact(label: l.payResultPaidNow, value: paid.format(locale)),
              _Fact(label: l.boostIfNoOne, value: l.boostYouGetItBack),
            ],
          ),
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
    ref.listen(provider, (_, after) {
      // The order can close before CheckoutSection even mounts.
      if (after.asData?.value case final order?) _onClosed(order);
    });

    Widget notice(InfoNotice notice) => SingleChildScrollView(
      padding: AppScrollPadding.page(context),
      child: notice,
    );

    return AsyncView<PaymentOrder>(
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
          return notice(
            InfoNotice(
              message: l.boostRefresh,
              tone: StatusTone.waiting,
              actionLabel: l.actionRefresh,
              onAction: _reload,
            ),
          );
        }
        if (!order.status.isCollectable) {
          final refund = _unappliedRefund(order);
          if (refund != null) {
            return notice(
              _lateRefundNotice(context, refund, onRefresh: _reload),
            );
          }
          final copy = paymentOrderStatusCopy(context, order.status);
          return notice(
            InfoNotice(
              title: copy.label,
              tone: copy.tone,
              icon: copy.icon,
              message: l.boostRefresh,
              actionLabel: l.actionRefresh,
              onAction: _reload,
            ),
          );
        }
        return CheckoutSection(
          key: ValueKey(quote.reference),
          orderReference: quote.reference,
          onSettled: () => _onClosed(ref.read(provider).requireValue),
          editAction: state.canEdit
              ? PaymentResultAction(
                  label: l.boostChangeQuote,
                  onPressed: widget.onEdit,
                )
              : null,
          exitAction: PaymentResultAction(
            label: l.paymentSuccessViewRequestAction,
            onPressed: () =>
                context.leavePaymentForRequest(state.deliveryRequestId),
          ),
          summary: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              PaymentAmountHero(
                amount: quote.cost,
                label: l.moneyYouPay,
                caption: l.boostAsSoonAsYouPay,
              ),
              if (state.isBoosted) ...[
                const SizedBox(height: AppSpace.md),
                Builder(
                  builder: (context) => HintLine(
                    text: l.boostGoesUp(
                      state.senderCost.textFor(context, MoneySide.pays),
                      quote.target.textFor(context, MoneySide.pays),
                    ),
                    icon: Icons.rocket_launch_outlined,
                  ),
                ),
              ],
            ],
          ),
        );
      },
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
