/// Cancel a delivery.
///
/// **The consequence is shown before the confirmation, and every figure in it
/// comes from the server.** `GET /api/deals/<id>/cancellation` returns this
/// side's quote, and this screen renders exactly that. No percentage, no cap
/// and no cutoff is hard-coded, because they are policy frozen onto the deal
/// at funding time and two deals a day apart can differ.
///
/// The quote answers `200` even when cancellation is refused, because the
/// refusal is the thing the user came to find out.
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/app_state.dart';
import '../../app/router.dart';
import '../../core/api/api_exception.dart';
import '../../core/format/locale_formats.dart';
import '../../core/money/local_prices.dart';
import '../../data/repositories.dart';
import '../../design/components/feedback.dart';
import '../../design/components/money.dart';
import '../../design/components/navigation.dart';
import '../../design/components/primitives.dart';
import '../../design/components/sheets.dart';
import '../../design/components/status.dart';
import '../../design/layout/app_scaffold.dart';
import '../../design/tokens.dart';
import '../../domain/cancellation.dart';
import '../../l10n/app_localizations.dart';

class CancelScreen extends ConsumerStatefulWidget {
  const CancelScreen({required this.dealId, super.key});

  final int dealId;

  @override
  ConsumerState<CancelScreen> createState() => _CancelScreenState();
}

class _CancelScreenState extends ConsumerState<CancelScreen> {
  bool _busy = false;

  Future<void> _cancel(CancellationQuote quote, {LocalRate? paidRate}) async {
    final l = L.of(context);

    final body = quote.isMoneyless
        ? l.cancelKeepAction
        : quote.isSender
        ? (quote.isFullRefund ? l.cancelFullRefund : l.cancelWithCompensation)
        : quote.compensatesTraveler
        ? l.cancelTravelerCompensation(
            quote.travelerCompensation!.textFor(context, MoneySide.earns),
          )
        : quote.isFullRefund
        ? l.cancelTravelerFullRefund
        : l.cancelTravelerNoPay;

    final confirmed = await confirmAction(
      context,
      title: l.cancelTitle,
      body: body,
      confirmLabel: l.cancelConfirmAction,
      cancelLabel: l.cancelKeepAction,
      isDestructive: true,
      // The sender's figures are repeated inside the dialog, not left behind
      // on the screen: this is the moment the money actually moves.
      consequence: quote.isMoneyless || !quote.isSender
          ? null
          : LocalMoney.paid(
              rate: paidRate,
              child: _Outcome(quote: quote),
            ),
    );
    if (!confirmed || !mounted) return;

    setState(() => _busy = true);
    try {
      final result = await ref
          .read(dealRepositoryProvider)
          .cancel(dealId: widget.dealId);
      if (!mounted) return;
      refreshVolatileState(ref);
      final settlement = result.outcome.settlement;
      final refundedInFull =
          quote.isSender &&
          settlement != null &&
          !settlement.isMoneyless &&
          settlement.isFullRefund;
      AppSnack.success(
        context,
        refundedInFull ? l.cancelRefundOnWay : l.cancelCancelledTitle,
      );
      context
        ..pop()
        ..openDeal(widget.dealId);
    } on ApiException catch (error) {
      if (!mounted) return;
      if (error.code.impliesStaleClientState) refreshVolatileState(ref);
      ref.invalidate(dealCancellationQuoteProvider(widget.dealId));
      AppSnack.failure(context, error);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = L.of(context);
    final locale = Localizations.localeOf(context);
    final quote = ref.watch(dealCancellationQuoteProvider(widget.dealId));
    final paidRate = ref
        .watch(dealDetailProvider(widget.dealId))
        .value
        ?.paidRate;

    return LocalMoney.paid(
      rate: paidRate,
      child: AppScaffold(
        topBar: AppTopBar(title: l.cancelTitle, showBack: true),
        body: AsyncView<CancellationQuote>(
          value: quote,
          onRetry: () =>
              ref.invalidate(dealCancellationQuoteProvider(widget.dealId)),
          loading: () => const Padding(
            padding: EdgeInsets.all(AppSpace.gutter),
            child: SkeletonDetail(),
          ),
          data: (data) {
            if (!data.allowed) return _Refused(quote: data);

            return ListView(
              padding: AppScrollPadding.pageWithFooter(context),
              children: [
                SectionHeader(title: l.cancelOutcomeTitle),

                if (data.isMoneyless)
                  InfoNotice(
                    message: l.depositRefundNote,
                    icon: Icons.info_outline_rounded,
                  )
                else
                  _Outcome(quote: data),

                if (data.isLate) ...[
                  const SizedBox(height: AppSpace.lg),
                  InfoNotice(
                    message: l.cancelWithCompensation,
                    tone: StatusTone.waiting,
                    icon: Icons.schedule_rounded,
                  ),
                ],

                if (data.cutoffAt != null && !data.isLate) ...[
                  const SizedBox(height: AppSpace.lg),
                  Text(
                    LocaleFormats.dateTime(locale, data.cutoffAt!),
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: context.colors.textTertiary,
                    ),
                  ),
                ],
              ],
            );
          },
        ),
        footer: quote.value?.allowed ?? false
            ? AppButton(
                label: l.cancelConfirmAction,
                variant: AppButtonVariant.destructive,
                isLoading: _busy,
                onPressed: () => _cancel(quote.value!, paidRate: paidRate),
              )
            : null,
      ),
    );
  }
}

/// The server's outcome for this side, rendered. Nothing here is derived.
class _Outcome extends StatelessWidget {
  const _Outcome({required this.quote});

  final CancellationQuote quote;

  @override
  Widget build(BuildContext context) {
    final l = L.of(context);

    if (!quote.isSender) {
      final message = quote.compensatesTraveler
          ? l.cancelTravelerCompensation(
              quote.travelerCompensation!.textFor(context, MoneySide.earns),
            )
          : quote.isFullRefund
          ? l.cancelTravelerFullRefund
          : l.cancelTravelerNoPay;
      return Text(
        message,
        style: Theme.of(
          context,
        ).textTheme.bodyMedium?.copyWith(color: context.colors.textSecondary),
      );
    }

    return MoneyBreakdown(
      side: MoneySide.pays,
      lines: [
        if (quote.collected != null)
          MoneyLine(label: l.moneyTotalPaid, amount: quote.collected!),
        if (quote.notRefunded != null && quote.notRefunded!.isPositive)
          MoneyLine(label: l.moneyNotRefunded, amount: quote.notRefunded!),
        if (quote.senderRefund != null)
          MoneyLine.total(
            label: l.moneyRefundToYou,
            amount: quote.senderRefund!,
          ),
      ],
    );
  }
}

/// Cancellation is not available. The refusal code says why, and each reason
/// has a different next step.
class _Refused extends ConsumerWidget {
  const _Refused({required this.quote});

  final CancellationQuote quote;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = L.of(context);

    final body = switch (quote.refusalCode) {
      'cancellation_not_available_after_pickup' => l.cancelAfterPickupBody,
      'use_pre_funding_cancellation' => l.depositRefundNote,
      'not_authorized' => l.stateForbiddenBody,
      _ => l.staleDealClosed,
    };

    // After pickup a dispute may still be the way out — but only when the
    // server says so. Offering it from the refusal code alone ignored the
    // window and any dispute already on file, so a completed, protection-
    // expired delivery still showed "Open a dispute".
    final canDispute =
        quote.refusalCode == 'cancellation_not_available_after_pickup' &&
        (ref
                .watch(dealDetailProvider(quote.dealId))
                .value
                ?.availableActions
                .contains('open_dispute') ??
            false);

    return ListView(
      padding: AppScrollPadding.page(context),
      children: [
        AppEmptyState(
          title: l.cancelNotAllowedTitle,
          body: body,
          icon: Icons.block_rounded,
          actionLabel: canDispute ? l.dealActionDispute : null,
          onAction: canDispute
              ? () => context.openDisputeForm(quote.dealId)
              : null,
        ),
      ],
    );
  }
}
