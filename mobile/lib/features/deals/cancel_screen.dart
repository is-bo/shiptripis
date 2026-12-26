/// Cancel a delivery.
///
/// **The consequence is shown before the confirmation, and every figure in it
/// comes from the server.** `GET /api/deals/<id>/cancellation` returns this
/// side's quote, and this screen renders exactly that. No percentage, no cap
/// and no cutoff is hard-coded, because they are policy frozen onto the deal
/// at funding time and two deals a day apart can differ.
///
/// After pickup there is no cancellation at all; the path is a dispute. The
/// server says so through `refusal_code`, and the client renders that rather
/// than deciding it.
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/app_state.dart';
import '../../app/router.dart';
import '../../core/api/api_exception.dart';
import '../../core/format/locale_formats.dart';
import '../../core/money/local_prices.dart';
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
import '../../domain/cancellation.dart';
import '../../domain/deal.dart';
import '../../l10n/app_localizations.dart';
import '../common/next_step.dart' show dealParcelName;
import 'deal_parts.dart' show otherPerson;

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
              child: _ConfirmFigures(quote: quote),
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
    final accountId = ref.watch(accountProvider.select((a) => a?.id));
    final quote = ref.watch(dealCancellationQuoteProvider(widget.dealId));
    final deal = ref.watch(dealDetailProvider(widget.dealId)).value;
    final paidRate = deal?.paidRate;
    final loadedQuote = quote.value;
    final isSender =
        loadedQuote?.isSender ??
        (accountId != null && deal != null ? deal.isSender(accountId) : true);
    final other = deal == null
        ? (isSender ? l.dealTheTraveler : l.dealTheSender)
        : otherPerson(l, deal, isSender: isSender);
    final canCancel = loadedQuote?.allowed ?? false;

    return LocalMoney.paid(
      rate: paidRate,
      child: AppScaffold(
        topBar: AppTopBar(
          title: l.cancelTitle,
          subtitle: deal == null
              ? null
              : l.disputeAbout(dealParcelName(l, deal), other),
          showBack: true,
        ),
        body: AsyncView<CancellationQuote>(
          value: quote,
          onRetry: () =>
              ref.invalidate(dealCancellationQuoteProvider(widget.dealId)),
          loading: () => const Padding(
            padding: EdgeInsets.all(AppSpace.gutter),
            child: SkeletonDetail(),
          ),
          data: (data) {
            if (!data.allowed) return _Refused(quote: data, deal: deal);
            return _CancelBody(quote: data, otherName: other);
          },
        ),
        footer: canCancel
            ? Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  AppButton(
                    label: l.cancelConfirmAction,
                    variant: AppButtonVariant.destructive,
                    isLoading: _busy,
                    onPressed: () => _cancel(loadedQuote!, paidRate: paidRate),
                  ),
                  const SizedBox(height: AppSpace.xs),
                  AppButton(
                    label: l.cancelKeepAction,
                    variant: AppButtonVariant.tertiary,
                    onPressed: _busy
                        ? null
                        : () => Navigator.of(context).maybePop(),
                  ),
                ],
              )
            : null,
      ),
    );
  }
}

class _CancelBody extends StatelessWidget {
  const _CancelBody({required this.quote, required this.otherName});

  final CancellationQuote quote;
  final String otherName;

  @override
  Widget build(BuildContext context) {
    final l = L.of(context);
    final locale = Localizations.localeOf(context);
    final freeUntil =
        quote.isSender &&
            !quote.isMoneyless &&
            !quote.isLate &&
            !quote.causedByTraveler &&
            quote.cutoffAt != null
        ? l.cancelFreeUntil(LocaleFormats.dateTime(locale, quote.cutoffAt!))
        : null;

    if (quote.isMoneyless) {
      return ListView(
        padding: AppScrollPadding.pageWithFooter(context, top: AppSpace.xs),
        children: [
          InfoNotice(
            message: l.depositRefundNote,
            icon: Icons.info_outline_rounded,
          ),
        ],
      );
    }

    if (!quote.isSender) {
      final message = quote.compensatesTraveler
          ? l.cancelTravelerCompensation(
              quote.travelerCompensation!.textFor(context, MoneySide.earns),
            )
          : quote.isFullRefund
          ? l.cancelTravelerFullRefund
          : l.cancelTravelerNoPay;
      return ListView(
        padding: AppScrollPadding.pageWithFooter(context, top: AppSpace.xs),
        children: [
          AppCard(
            child: Text(message, style: Theme.of(context).textTheme.bodyLarge),
          ),
        ],
      );
    }

    final hasNotRefunded =
        quote.notRefunded != null && quote.notRefunded!.isPositive;
    final rows = <Widget>[
      if (hasNotRefunded)
        AppRow(
          icon: Icons.schedule_rounded,
          title: l.cancelNotRefundedTitle(
            quote.notRefunded!.textFor(
              context,
              MoneySide.pays,
              rate: quote.notRefundedRate,
            ),
          ),
          subtitle: quote.isLate ? l.cancelLateReason(otherName) : null,
        )
      else if (quote.isFullRefund)
        AppRow(
          icon: Icons.check_circle_outline_rounded,
          title: l.cancelFullRefund,
          subtitle: freeUntil,
        ),
      if (quote.senderRefund == null && quote.collected != null)
        AppRow(
          icon: Icons.payments_outlined,
          title: l.moneyTotalPaid,
          trailing: MoneyText(quote.collected!, side: MoneySide.pays),
        ),
      if (quote.senderRefund != null && quote.senderRefund!.isPositive)
        AppRow(
          icon: Icons.credit_card_rounded,
          title: l.disputeBackHowPaidTitle,
        ),
    ];

    return ListView(
      padding: AppScrollPadding.pageWithFooter(context, top: AppSpace.xs),
      children: [
        if (quote.senderRefund != null) ...[
          LocalMoney.paid(
            rate: quote.refundRate,
            child: MoneyHero(
              amount: quote.senderRefund!,
              label: l.cancelYouGetBack,
              side: MoneySide.pays,
              caption: quote.collected == null
                  ? null
                  : l.disputeOfYouPaid(
                      quote.collected!.textFor(
                        context,
                        MoneySide.pays,
                        rate: quote.collectedRate,
                      ),
                    ),
            ),
          ),
          const SizedBox(height: AppSpace.md),
        ],
        if (rows.isNotEmpty) AppRowCard(children: rows),
        if (!hasNotRefunded && quote.isLate) ...[
          const SizedBox(height: AppSpace.md),
          InfoNotice(
            message: l.cancelWithCompensation,
            tone: StatusTone.waiting,
            icon: Icons.schedule_rounded,
          ),
        ],
        if (!quote.isFullRefund && !hasNotRefunded && freeUntil != null) ...[
          const SizedBox(height: AppSpace.md),
          HintLine(text: freeUntil, icon: Icons.schedule_rounded),
        ],
      ],
    );
  }
}

/// The sender's figures repeated inside the final confirmation dialog.
class _ConfirmFigures extends StatelessWidget {
  const _ConfirmFigures({required this.quote});

  final CancellationQuote quote;

  @override
  Widget build(BuildContext context) {
    final l = L.of(context);
    return MoneyBreakdown(
      side: MoneySide.pays,
      lines: [
        if (quote.collected != null)
          MoneyLine(
            label: l.moneyTotalPaid,
            amount: quote.collected!,
            rate: quote.collectedRate,
          ),
        if (quote.notRefunded != null && quote.notRefunded!.isPositive)
          MoneyLine(
            label: l.moneyNotRefunded,
            amount: quote.notRefunded!,
            rate: quote.notRefundedRate,
          ),
        if (quote.senderRefund != null)
          MoneyLine.total(
            label: l.moneyRefundToYou,
            amount: quote.senderRefund!,
            rate: quote.refundRate,
          ),
      ],
    );
  }
}

/// Cancellation is not available. The refusal code says why, and each reason
/// has a different next step.
class _Refused extends StatelessWidget {
  const _Refused({required this.quote, required this.deal});

  final CancellationQuote quote;
  final Deal? deal;

  @override
  Widget build(BuildContext context) {
    final l = L.of(context);

    final body = switch (quote.refusalCode) {
      'cancellation_not_available_after_pickup' => l.cancelAfterPickupBody,
      'use_pre_funding_cancellation' => l.depositRefundNote,
      'not_authorized' => l.stateForbiddenBody,
      _ => l.staleDealClosed,
    };

    // After pickup a dispute may still be the way out — but only when the
    // server says so.
    final canDispute =
        quote.refusalCode == 'cancellation_not_available_after_pickup' &&
        (deal?.availableActions.contains('open_dispute') ?? false);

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
