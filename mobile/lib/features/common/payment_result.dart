/// Every payment result in the app, in one visual system (J7D).
///
/// A posting payment that just published a request, a Deal balance paid in
/// full, a
/// payment someone else made, a return from the provider that has not been
/// confirmed yet, a declined card, an abandoned checkout, a payment opened long
/// after it was settled — each used to be a generic receipt or a one-line
/// notice. They are now one layout with different words: a mark,
///
/// what was paid for, one heading, the sum, the route, then a card with the
/// outcome and the figures, and what happens next. "Paid in full" is a pill,
/// never "Remaining €0.00".
///
/// **Nothing here is a claim the server has not made.** A settled result is
/// only ever built from an order whose status is `paid`; every figure is a
/// server field rendered as it stands; "paid in full" is the server's
/// remaining balance being zero, not arithmetic; "someone else paid" is the
/// server's `last_paid_by`, never a name. The checking state has no seal and
/// no tick, because nothing has been confirmed.
library;

import 'package:flutter/material.dart';

import '../../core/money/money.dart';
import '../../design/components/money.dart';
import '../../design/components/primitives.dart';
import '../../design/components/status.dart';
import '../../design/components/route.dart';
import '../../design/identity.dart';
import '../../design/tokens.dart';
import '../../design/typography.dart';
import '../../domain/payment.dart';
import '../../l10n/app_localizations.dart';

/// Which outcome a result screen is describing.
enum PaymentResultKind {
  /// The server settled the obligation while the payer was here.
  received,

  /// The obligation was already settled when the payer arrived.
  alreadyComplete,

  /// Back from the provider; the server has not said yet.
  checking,

  /// Still not said, past the automatic re-check budget.
  stillChecking,

  /// The provider reported the payment failed.
  failed,

  /// The checkout was abandoned or expired. Not a failure.
  cancelled;

  bool get isSettled => this == received || this == alreadyComplete;
}

/// One figure in the result's ledger.
@immutable
class PaymentResultLine {
  const PaymentResultLine({
    required this.label,
    required this.amount,
    this.isCredit = false,
    this.isEmphasised = false,
  });

  final String label;
  final Money amount;

  /// Money that reduced what was owed (a credited deposit): shown with a minus
  /// sign so it can never read as a second charge.
  final bool isCredit;

  final bool isEmphasised;
}

/// A button on a result.
@immutable
class PaymentResultAction {
  const PaymentResultAction({
    required this.label,
    required this.onPressed,
    this.icon,
  });

  final String label;
  final VoidCallback onPressed;
  final IconData? icon;
}

/// The words and figures of one result. Built by [settledPaymentResult] (and
/// by the checkout for its in-flight states); rendered by [PaymentResultView].
@immutable
class PaymentResultContent {
  const PaymentResultContent({
    required this.kind,
    required this.title,
    this.eyebrow,
    this.amount,
    this.charged,
    this.amountLabel,
    this.lead,
    this.outcome,
    this.lines = const [],
    this.paidInFull = false,
    this.ledgerNote,
    this.nextStep,
  });

  final PaymentResultKind kind;
  final String title;

  /// What the payment was for, in words.
  final String? eyebrow;

  /// The hero figure: what was just paid (canonical EUR).
  final Money? amount;

  /// What the card was actually charged when that was not euros. Never a
  /// guest's currency and never an estimate.
  final Money? charged;

  /// How a screen reader names [amount] ("Amount paid").
  final String? amountLabel;

  /// One supporting sentence under the heading.
  final String? lead;

  /// The payment's effect, stated as a fact ("Your request is now published").
  final String? outcome;

  final List<PaymentResultLine> lines;

  /// The server's remaining balance is zero. Rendered as a pill.
  final bool paidInFull;

  final String? ledgerNote;

  /// What the payer does next, under "What happens next".
  final String? nextStep;
}

// ---------------------------------------------------------------------------
// Content
// ---------------------------------------------------------------------------

/// What a result screen calls a payment, from the server's purpose and its own
/// figures. A Deal balance with a credited deposit, or one that has taken more
/// than one payment, is the *remaining* delivery payment. Reuses the J7C words.
String paymentResultPurposeLabel(L l, PaymentOrder order) {
  switch (order.purpose) {
    case PaymentPurpose.postingDeposit:
      return l.guestPurposeDeposit;
    case PaymentPurpose.boost:
      return l.guestPurposeBoost;
    case PaymentPurpose.unknown:
      return l.guestPurposeOther;
    case PaymentPurpose.dealBalance:
      final applied = order.attempts
          .where((a) => a.status == PaymentAttemptStatus.succeeded)
          .length;
      return order.hasCredit || applied > 1
          ? l.guestPurposeRemaining
          : l.guestPurposeDelivery;
  }
}

/// [amount] formatted for use inside a sentence. In Arabic the figure is
/// wrapped in a left-to-right isolate, so "30,00 €" is not reordered into
/// "€ 30,00" by the surrounding right-to-left text (found on a rendered screen,
/// J7D); elsewhere it is unchanged.
///
/// In J7E, [Money.format] performs this formatting universally; this helper
/// delegates directly to it.
String paymentResultFigure(Money amount, Locale locale) =>
    amount.format(locale);

/// The payment that just settled, as the server reports it.
///
/// Prefers the settlement block's `last_payment_eur_cents` (J7D); falls back
/// to the newest succeeded attempt, then to the cumulative figure, so an older
/// server still produces a truthful — if less specific — amount.
Money? lastPaymentOf(PaymentOrder order) {
  final settlement = order.settlement;
  if (settlement?.lastPayment != null) return settlement!.lastPayment;
  for (final attempt in order.attempts) {
    if (attempt.status == PaymentAttemptStatus.succeeded &&
        attempt.amount != null) {
      return attempt.amount;
    }
  }
  return settlement?.paid ?? order.paid;
}

/// Whether someone other than the Sender made the payment that just settled.
bool lastPaidByGuest(PaymentOrder order) {
  final settlement = order.settlement;
  final who = settlement?.lastPaidBy ?? settlement?.paidBy;
  if (who != null) return who == 'guest';
  for (final attempt in order.attempts) {
    if (attempt.status == PaymentAttemptStatus.succeeded) {
      return attempt.isGuestPayment;
    }
  }
  return false;
}

/// The exact card amount the owner paid in a non-euro currency, or null when
/// paid in euros, paid in several parts, or paid by a guest.
Money? chargedPaymentOf(PaymentOrder order) {
  if (lastPaidByGuest(order)) return null;
  if (order.settlement case final settlement?) return settlement.charged;
  final succeeded = [
    for (final attempt in order.attempts)
      if (attempt.status == PaymentAttemptStatus.succeeded) attempt,
  ];
  if (succeeded.length != 1 || succeeded.first.isGuestPayment) return null;
  return succeeded.first.charged;
}

/// The exact card amount being refunded in a non-euro currency when every
/// non-failed refund has a `charged` amount in one currency and their euro
/// amounts add up to [PaymentOrder.refunded], else null.
Money? chargedRefundOf(PaymentOrder order) {
  final target = order.refunded;
  if (target == null || !target.isPositive) return null;
  var eurMinor = 0;
  var chargedMinor = 0;
  Money? first;
  for (final refund in order.refunds) {
    if (refund.status == PaymentRefundStatus.failed) continue;
    final amount = refund.amount;
    final charged = refund.charged;
    if (amount == null ||
        charged == null ||
        amount.currency != target.currency ||
        amount.exponent != target.exponent) {
      return null;
    }
    first ??= charged;
    if (charged.currency != first.currency ||
        charged.exponent != first.exponent) {
      return null;
    }
    eurMinor += amount.minorUnits;
    chargedMinor += charged.minorUnits;
  }
  if (first == null || eurMinor != target.minorUnits) return null;
  return Money.minor(chargedMinor, first.currency, first.exponent);
}

/// The result for an order the server reports settled.
///
/// [justPaid] distinguishes "Payment received" (the payer watched it settle)
/// from "This payment is already complete" (it was settled when they came).
/// A posting payment passes [requestPublished] from the request's own status;
/// a Deal passes nothing.
PaymentResultContent settledPaymentResult({
  required L l,
  required Locale locale,
  required PaymentOrder order,
  required bool justPaid,
  bool requestPublished = false,
}) {
  final settlement = order.settlement;
  final paidNow = lastPaymentOf(order);
  final charged = chargedPaymentOf(order);
  final guest = lastPaidByGuest(order);
  final remaining = settlement?.remaining ?? order.outstanding;
  final credit = order.depositCredit ?? settlement?.depositCredited;
  final total = order.amount ?? settlement?.amount;
  final isPostingPayment = order.purpose == PaymentPurpose.postingDeposit;
  final hasRemaining = remaining != null && remaining.isPositive;

  final kind = justPaid
      ? PaymentResultKind.received
      : PaymentResultKind.alreadyComplete;
  final lead = guest && paidNow != null && paidNow.isPositive
      ? l.payResultSomeoneElsePaid(paymentResultFigure(paidNow, locale))
      : null;

  if (isPostingPayment) {
    return PaymentResultContent(
      kind: kind,
      title: justPaid ? l.guestPaidTitle : l.payResultAlreadyCompleteTitle,
      eyebrow: paymentResultPurposeLabel(l, order),
      amount: paidNow,
      charged: charged,
      amountLabel: l.paymentSuccessAmountPaid,
      lead: lead,
      outcome: requestPublished ? l.payResultRequestPublished : null,
      paidInFull: true,
      ledgerNote: l.payResultPaymentCoversTotal,
      nextStep: requestPublished ? l.payResultPaymentNext : null,
    );
  }

  if (order.purpose == PaymentPurpose.boost) {
    return PaymentResultContent(
      kind: kind,
      title: justPaid ? l.guestPaidTitle : l.payResultAlreadyCompleteTitle,
      eyebrow: l.guestPurposeBoost,
      amount: paidNow,
      charged: charged,
      amountLabel: l.paymentSuccessAmountPaid,
      lead: lead,
      paidInFull: order.status.isSettled && !hasRemaining,
      lines: [
        if (hasRemaining)
          PaymentResultLine(
            label: l.payResultRemaining,
            amount: remaining,
            isEmphasised: true,
          ),
      ],
    );
  }

  // A Deal balance (or any other obligation on a Deal).
  // Read top to bottom like a receipt: the total, what the posting payment
  // already covered, what was paid now, and anything still owed.
  final lines = <PaymentResultLine>[
    if (total != null && ((credit?.isPositive ?? false) || hasRemaining))
      PaymentResultLine(label: l.payResultDeliveryTotal, amount: total),
    if (credit != null && credit.isPositive)
      PaymentResultLine(
        label: l.moneyDepositPaid,
        amount: credit,
        isCredit: true,
      ),
    if (paidNow != null && (hasRemaining || (credit?.isPositive ?? false)))
      PaymentResultLine(label: l.payResultPaidNow, amount: paidNow),
    if (hasRemaining)
      PaymentResultLine(
        label: l.payResultRemaining,
        amount: remaining,
        isEmphasised: true,
      ),
  ];
  return PaymentResultContent(
    kind: kind,
    title: justPaid ? l.guestPaidTitle : l.payResultAlreadyCompleteTitle,
    eyebrow: paymentResultPurposeLabel(l, order),
    amount: paidNow,
    charged: charged,
    amountLabel: l.paymentSuccessAmountPaid,
    lead: lead,
    outcome: order.status.isSettled && !hasRemaining ? l.protectionTitle : null,
    lines: lines,
    // `paid` is the server saying the whole obligation is covered; a balance
    // with anything left is `partially_paid`. No subtraction here.
    paidInFull: order.status.isSettled && !hasRemaining,
    ledgerNote: hasRemaining
        ? l.payResultRemainingNote(paymentResultFigure(remaining, locale))
        : null,
    nextStep: hasRemaining ? null : l.payResultDealNext,
  );
}

// ---------------------------------------------------------------------------
// The mark
// ---------------------------------------------------------------------------

/// The one graphic on a result. Decorative: the heading carries the outcome.
///
/// A settled result is a green tick. Checking gets a quiet ring and
/// never a tick; failed and cancelled get a plain disc, not a red alarm.
class PaymentResultMark extends StatelessWidget {
  const PaymentResultMark({required this.kind, this.size = 64, super.key});

  final PaymentResultKind kind;
  final double size;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final reduceMotion = MediaQuery.maybeDisableAnimationsOf(context) ?? false;

    Widget disc({required Color fill, required Widget child}) => Container(
      width: size,
      height: size,
      decoration: BoxDecoration(color: fill, shape: BoxShape.circle),
      alignment: Alignment.center,
      child: child,
    );

    final mark = switch (kind) {
      PaymentResultKind.received ||
      PaymentResultKind.alreadyComplete => DoneMark(size: size),
      PaymentResultKind.checking => SizedBox(
        width: size,
        height: size,
        child: Stack(
          alignment: Alignment.center,
          children: [
            disc(
              fill: c.surfaceSunken,
              child: Icon(
                Icons.schedule_rounded,
                size: size * 0.4,
                color: c.textSecondary,
              ),
            ),
            SizedBox(
              width: size,
              height: size,
              child: CircularProgressIndicator(
                // A still arc when the system asks for less motion.
                value: reduceMotion ? 0.25 : null,
                strokeWidth: 2.5,
                valueColor: AlwaysStoppedAnimation(c.brandInk),
                backgroundColor: c.hairline,
              ),
            ),
          ],
        ),
      ),
      PaymentResultKind.stillChecking => disc(
        fill: c.surfaceSunken,
        child: Icon(
          Icons.schedule_rounded,
          size: size * 0.42,
          color: c.textSecondary,
        ),
      ),
      PaymentResultKind.failed => disc(
        fill: c.dangerSoft,
        child: Icon(
          Icons.credit_card_off_rounded,
          size: size * 0.42,
          color: c.danger,
        ),
      ),
      PaymentResultKind.cancelled => disc(
        fill: c.surfaceSunken,
        child: Icon(
          Icons.remove_rounded,
          size: size * 0.42,
          color: c.textSecondary,
        ),
      ),
    };
    return ExcludeSemantics(child: mark);
  }
}

// ---------------------------------------------------------------------------
// The view
// ---------------------------------------------------------------------------

/// One result, laid out. A column, so the host decides how it scrolls.
class PaymentResultView extends StatelessWidget {
  const PaymentResultView({
    required this.content,
    this.routeStops,
    this.primary,
    this.secondary,
    super.key,
  });

  final PaymentResultContent content;

  /// The request's own route, when the caller has it. Never assembled from
  /// guesses: absent means no route line at all.
  final List<InlineRouteStop>? routeStops;

  final PaymentResultAction? primary;
  final PaymentResultAction? secondary;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final text = Theme.of(context).textTheme;
    final locale = Localizations.localeOf(context);
    final item = content;
    final amount = item.amount;
    final hasLedger =
        item.outcome != null ||
        item.lines.isNotEmpty ||
        item.paidInFull ||
        item.ledgerNote != null;
    final l = L.of(context);

    // Landscape and small phones: a smaller mark and tighter rhythm, so the
    // heading and the button are not pushed off a 390-point-tall screen.
    final compact = MediaQuery.sizeOf(context).height < 560;

    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 520),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SizedBox(height: compact ? AppSpace.xs : AppSpace.lg),
            Center(
              child: PaymentResultMark(
                kind: item.kind,
                size: compact ? 48 : 64,
              ),
            ),
            SizedBox(height: compact ? AppSpace.md : AppSpace.lg),
            if (item.eyebrow != null) ...[
              ExcludeSemantics(
                child: Text(
                  item.eyebrow!,
                  textAlign: TextAlign.center,
                  style: text.titleSmall?.copyWith(color: c.textSecondary),
                ),
              ),
              const SizedBox(height: AppSpace.xs),
            ],
            // The outcome is the one thing a screen reader must hear, and hear
            // again when a checking screen turns into a result.
            Semantics(
              header: true,
              liveRegion: true,
              child: Text(
                item.title,
                textAlign: TextAlign.center,
                style: text.headlineMedium,
              ),
            ),
            if (amount != null && amount.isPositive) ...[
              const SizedBox(height: AppSpace.sm),
              if (item.charged case final charged?) ...[
                MoneyHero.exact(
                  amount: amount,
                  charged: charged,
                  label: l.offerYouPaid,
                ),
                if (item.paidInFull) ...[
                  const SizedBox(height: AppSpace.md),
                  PaidFullRefundCard(charged: charged),
                ],
              ] else
                Semantics(
                  // Its own node: the figure is read with what it paid for,
                  // not run together with the heading above it.
                  container: true,
                  label: l.a11yPaymentResultAmount(
                    item.amountLabel ?? '',
                    amount.format(locale),
                    item.eyebrow ?? '',
                  ),
                  excludeSemantics: true,
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      amount.format(locale),
                      // "30,00 €", never "€ 30,00", inside an Arabic page.
                      textDirection: TextDirection.ltr,
                      maxLines: 1,
                      style: AppTypography.heroMoney(
                        context,
                        color: c.textPrimary,
                      ),
                    ),
                  ),
                ),
            ],
            if (routeStops != null && routeStops!.length >= 2) ...[
              const SizedBox(height: AppSpace.xs),
              Center(
                child: InlineRoute(
                  stops: routeStops!,
                  style: text.bodyMedium?.copyWith(
                    color: c.textSecondary,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ),
            ],
            if (item.lead != null) ...[
              const SizedBox(height: AppSpace.sm),
              Text(
                item.lead!,
                textAlign: TextAlign.center,
                style: text.bodyMedium?.copyWith(color: c.textSecondary),
              ),
            ],
            if (hasLedger) ...[
              const SizedBox(height: AppSpace.lg),
              _Ledger(content: item),
            ],
            if (item.nextStep != null) ...[
              const SizedBox(height: AppSpace.lg),
              Semantics(
                container: true,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(l.payResultNextTitle, style: text.titleSmall),
                    const SizedBox(height: AppSpace.xs),
                    Text(
                      item.nextStep!,
                      style: text.bodyMedium?.copyWith(color: c.textSecondary),
                    ),
                  ],
                ),
              ),
            ],
            if (primary != null) ...[
              const SizedBox(height: AppSpace.lg),
              AppButton(
                label: primary!.label,
                icon: primary!.icon,
                onPressed: primary!.onPressed,
              ),
            ],
            if (secondary != null) ...[
              SizedBox(
                height: primary != null
                    ? AppSpace.sm
                    : (compact ? AppSpace.md : AppSpace.lg),
              ),
              AppButton(
                label: secondary!.label,
                icon: secondary!.icon,
                variant: AppButtonVariant.tertiary,
                onPressed: secondary!.onPressed,
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// The card under the heading: the outcome, the figures, the pill.
class _Ledger extends StatelessWidget {
  const _Ledger({required this.content});

  final PaymentResultContent content;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final text = Theme.of(context).textTheme;
    final locale = Localizations.localeOf(context);
    final l = L.of(context);

    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (content.outcome != null)
            Row(
              children: [
                ExcludeSemantics(
                  child: Icon(
                    Icons.verified_outlined,
                    size: AppIconSize.medium,
                    color: c.success,
                  ),
                ),
                const SizedBox(width: AppSpace.sm),
                Expanded(child: Text(content.outcome!, style: text.titleSmall)),
              ],
            ),
          if (content.outcome != null && content.lines.isNotEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: AppSpace.md),
              child: Divider(height: 1, color: c.hairline),
            )
          else if (content.outcome != null && content.paidInFull)
            const SizedBox(height: AppSpace.md),
          for (final line in content.lines)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: AppSpace.xs),
              child: Semantics(
                container: true,
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.baseline,
                  textBaseline: TextBaseline.alphabetic,
                  children: [
                    Expanded(
                      child: Text(
                        line.label,
                        style: line.isEmphasised
                            ? text.titleSmall
                            : text.bodyMedium?.copyWith(color: c.textSecondary),
                      ),
                    ),
                    const SizedBox(width: AppSpace.md),
                    Text(
                      line.isCredit
                          ? '−${line.amount.format(locale)}'
                          : line.amount.format(locale),
                      textDirection: TextDirection.ltr,
                      style: AppTypography.money(
                        context,
                        color: line.isCredit ? c.success : c.textPrimary,
                        weight: line.isEmphasised ? 700 : 600,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          if (content.paidInFull) ...[
            if (content.lines.isNotEmpty) const SizedBox(height: AppSpace.md),
            Align(
              alignment: AlignmentDirectional.centerStart,
              // Its own node, not run together with the figures above.
              child: Semantics(
                container: true,
                child: StatusPill(
                  label: l.payResultPaidInFull,
                  tone: StatusTone.good,
                  icon: Icons.check_rounded,
                  compact: true,
                ),
              ),
            ),
          ],
          if (content.ledgerNote != null) ...[
            const SizedBox(height: AppSpace.md),
            Text(
              content.ledgerNote!,
              style: text.bodySmall?.copyWith(color: c.textSecondary),
            ),
          ],
        ],
      ),
    );
  }
}

/// What a full refund returns when the card was charged in a non-euro currency.
class PaidFullRefundCard extends StatelessWidget {
  const PaidFullRefundCard({required this.charged, super.key});

  final Money charged;

  @override
  Widget build(BuildContext context) {
    final l = L.of(context);
    final locale = Localizations.localeOf(context);
    return AppRowCard(
      children: [
        AppRow(
          icon: Icons.undo_rounded,
          title: l.payResultFullRefundTitle,
          subtitle: l.payResultFullRefundBody(charged.format(locale)),
        ),
      ],
    );
  }
}
