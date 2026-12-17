/// Earnings.
///
/// The traveler's money, read from the server only. At the top sits an
/// overview per currency (EUR and DZD are never added together) built from the
/// payout rows the server returned and, for money not earned yet, the frozen
/// deal terms of the member's live carrying deals. Nothing is estimated: a
/// bucket whose source is missing is left out, each payout counts once, and
/// the overview waits until the history page returned is the whole history.
///
/// Below it, the payout history: each entry names its parcel by tracking
/// number, and opens the authoritative payout detail.
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/app_state.dart';
import '../../app/router.dart';
import '../../core/format/locale_formats.dart';
import '../../core/money/money.dart';
import '../../core/session/session.dart';
import '../../design/components/feedback.dart';
import '../../design/components/money.dart';
import '../../design/components/navigation.dart';
import '../../design/components/primitives.dart';
import '../../design/components/status.dart';
import '../../design/components/tracking.dart';
import '../../design/layout/app_scaffold.dart';
import '../../design/tokens.dart';
import '../../domain/deal.dart';
import '../../domain/money_perspective.dart';
import '../../domain/payout.dart';
import '../../l10n/app_localizations.dart';
import '../common/status_copy.dart';

/// The five figures an earnings overview distinguishes. Each payout and each
/// live deal lands in at most one of them.
enum EarningsBucket { paidOut, inProtection, awaitingPayout, held, expected }

@immutable
class EarningsCurrencyTotals {
  const EarningsCurrencyTotals({required this.currency, required this.buckets});

  final String currency;
  final Map<EarningsBucket, Money> buckets;
}

@immutable
class EarningsOverview {
  const EarningsOverview(this.currencies);

  final List<EarningsCurrencyTotals> currencies;

  bool get isEmpty => currencies.isEmpty;
}

/// Groups the server's payout rows and live carrying deals into the overview.
///
/// * A payout row counts under the currency it settles in: DZD settlements use
///   the server's snapshotted `dzd_amount`, everything else its canonical EUR
///   amount. The two currencies are never summed together.
/// * `awaiting_delivery` and `cancelled` payout obligations are left out: the
///   money is not earned (the live deal carries it as Expected) or will never
///   be paid.
/// * A payout tied to a deal that is still an active carrying deal is left out
///   of the payout buckets so its Expected amount is not counted twice.
/// * Expected comes only from active carrying deals whose frozen terms carry
///   the traveler's server amount.
EarningsOverview computeEarningsOverview({
  required List<PayoutListItem> payouts,
  required List<Deal> deals,
  required int? accountId,
}) {
  const exponents = {'EUR': 2, 'DZD': 0};
  final sums = <String, Map<EarningsBucket, int>>{};

  void add(String currency, EarningsBucket bucket, int? minor) {
    if (minor == null || minor <= 0) return;
    if (!exponents.containsKey(currency)) return;
    final buckets = sums.putIfAbsent(currency, () => {});
    buckets[bucket] = (buckets[bucket] ?? 0) + minor;
  }

  final activeDealIds = <int>{
    if (accountId != null)
      for (final deal in deals)
        if (deal.travelerId == accountId &&
            deal.activityState == ActivityState.active &&
            deal.deliveryConfirmedAt == null)
          deal.id,
  };

  final seen = <String>{};
  for (final item in payouts) {
    final mobile = item.mobile;
    if (mobile == null) continue;
    final key = mobile.reference.isNotEmpty ? mobile.reference : '#${item.id}';
    if (!seen.add(key)) continue;
    if (item.dealId > 0 && activeDealIds.contains(item.dealId)) continue;

    final bucket = switch (mobile.displayState) {
      PayoutDisplayState.paid => EarningsBucket.paidOut,
      PayoutDisplayState.protectionActive => EarningsBucket.inProtection,
      PayoutDisplayState.releasePending ||
      PayoutDisplayState.ready ||
      PayoutDisplayState.processing ||
      PayoutDisplayState.sent => EarningsBucket.awaitingPayout,
      PayoutDisplayState.needsAttention => EarningsBucket.held,
      PayoutDisplayState.awaitingDelivery ||
      PayoutDisplayState.cancelled ||
      PayoutDisplayState.unknown => null,
    };
    if (bucket == null) continue;

    final settlement = mobile.settlementCurrency?.toUpperCase();
    if (settlement == 'DZD' ||
        (settlement == null && (mobile.dzdAmount ?? 0) > 0)) {
      add('DZD', bucket, mobile.dzdAmount);
    } else if (settlement == null || settlement == 'EUR') {
      add('EUR', bucket, mobile.amountEurCents);
    }
  }

  if (accountId != null) {
    for (final deal in deals) {
      if (deal.travelerId != accountId) continue;
      if (deal.activityState != ActivityState.active) continue;
      if (deal.deliveryConfirmedAt != null) continue;
      final amount = deal.terms?.totalFor(MoneyPerspective.traveler);
      if (amount == null || !amount.isPositive) continue;
      add(
        amount.currency.toUpperCase(),
        EarningsBucket.expected,
        amount.minorUnits,
      );
    }
  }

  final currencies = <EarningsCurrencyTotals>[];
  for (final currency in const ['EUR', 'DZD']) {
    final bucketSums = sums[currency];
    if (bucketSums == null || bucketSums.isEmpty) continue;
    final buckets = <EarningsBucket, Money>{};
    for (final bucket in EarningsBucket.values) {
      final minor = bucketSums[bucket];
      if (minor == null || minor <= 0) continue;
      buckets[bucket] = Money.minor(minor, currency, exponents[currency]!);
    }
    if (buckets.isNotEmpty) {
      currencies.add(
        EarningsCurrencyTotals(currency: currency, buckets: buckets),
      );
    }
  }
  return EarningsOverview(currencies);
}

class PayoutsScreen extends ConsumerWidget {
  const PayoutsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = L.of(context);
    final historyAsync = ref.watch(payoutHistoryProvider);

    return AppScaffold(
      topBar: AppTopBar(
        title: l.earningsTitle,
        showBack: true,
        actions: [
          IconButton(
            tooltip: l.payoutMethodsTitle,
            icon: const Icon(Icons.account_balance_outlined),
            onPressed: () => context.openPayoutMethods(),
          ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: () async {
          ref.invalidate(payoutHistoryProvider);
          ref.invalidate(currentDealsProvider);
        },
        child: AsyncView<PayoutHistory>(
          value: historyAsync,
          onRetry: () => ref.invalidate(payoutHistoryProvider),
          loading: () => ListView(
            padding: AppScrollPadding.page(context),
            children: const [SkeletonCardList()],
          ),
          data: (history) {
            final empty = history.rows.isEmpty && !history.hasMore;
            final itemCount = empty
                ? 3
                : 1 + history.rows.length + (history.hasMore ? 1 : 0);
            return ListView.builder(
              padding: AppScrollPadding.page(context),
              physics: const AlwaysScrollableScrollPhysics(),
              itemCount: itemCount,
              itemBuilder: (context, index) {
                if (index == 0) {
                  return _EarningsOverviewSection(history: history);
                }
                if (empty) {
                  if (index == 1) {
                    return AppEmptyState(
                      title: l.payoutEmptyTitle,
                      body: l.payoutEmptyBody,
                      icon: Icons.payments_outlined,
                    );
                  }
                  return Padding(
                    padding: const EdgeInsets.only(top: AppSpace.lg),
                    child: AppButton(
                      label: l.payoutMethodsTitle,
                      variant: AppButtonVariant.secondary,
                      icon: Icons.account_balance_rounded,
                      onPressed: () => context.openPayoutMethods(),
                    ),
                  );
                }
                final rowIndex = index - 1;
                if (rowIndex < history.rows.length) {
                  return Padding(
                    padding: const EdgeInsets.only(bottom: AppSpace.md),
                    child: _PayoutItemCard(item: history.rows[rowIndex]),
                  );
                }
                final error = history.loadMoreError;
                if (error != null) {
                  final copy = describeFailure(context, error);
                  return InfoNotice(
                    title: copy.title,
                    message: copy.body,
                    tone: copy.tone,
                    icon: copy.icon,
                    actionLabel: l.actionRetry,
                    onAction: () => loadMorePayoutHistory(ref),
                  );
                }
                return AppButton(
                  label: l.payoutHistoryLoadMore,
                  variant: AppButtonVariant.secondary,
                  isLoading: history.loadingMore,
                  onPressed: () => loadMorePayoutHistory(ref),
                );
              },
            );
          },
        ),
      ),
    );
  }
}

String _bucketLabel(L l, EarningsBucket bucket) => switch (bucket) {
  EarningsBucket.paidOut => l.earningsPaidOut,
  EarningsBucket.inProtection => l.earningsInProtection,
  EarningsBucket.awaitingPayout => l.earningsAwaitingPayout,
  EarningsBucket.held => l.earningsHeld,
  EarningsBucket.expected => l.earningsExpected,
};

/// The per-currency overview at the top of the history.
///
/// With more pages still on the server the payout rows read so far are not the
/// whole history, so their buckets are left out rather than understated;
/// Expected still comes from the complete live-deals read.
class _EarningsOverviewSection extends ConsumerWidget {
  const _EarningsOverviewSection({required this.history});

  final PayoutHistory history;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = L.of(context);
    final c = context.colors;
    final text = Theme.of(context).textTheme;
    final accountId = ref.watch(accountProvider)?.id;
    final deals = accountId == null
        ? const <Deal>[]
        : ref.watch(currentDealsProvider).value ?? const <Deal>[];
    final overview = computeEarningsOverview(
      payouts: history.hasMore ? const <PayoutListItem>[] : history.rows,
      deals: deals,
      accountId: accountId,
    );
    if (overview.isEmpty) return const SizedBox.shrink();

    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpace.lg),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SectionHeader(title: l.earningsOverviewTitle),
          AppCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final (index, totals) in overview.currencies.indexed) ...[
                  if (index > 0) ...[
                    const SizedBox(height: AppSpace.md),
                    Divider(height: 1, color: c.hairline),
                    const SizedBox(height: AppSpace.md),
                  ],
                  Text(
                    totals.currency,
                    style: text.labelMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                      letterSpacing: 0.7,
                      color: c.textSecondary,
                    ),
                  ),
                  const SizedBox(height: AppSpace.sm),
                  for (final bucket in EarningsBucket.values)
                    if (totals.buckets[bucket] case final amount?)
                      Padding(
                        padding: const EdgeInsets.symmetric(
                          vertical: AppSpace.xs,
                        ),
                        child: LayoutBuilder(
                          builder: (context, constraints) {
                            final maxAmount = constraints.hasBoundedWidth
                                ? constraints.maxWidth * 0.5
                                : double.infinity;
                            return Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        _bucketLabel(l, bucket),
                                        style: text.bodyMedium,
                                      ),
                                      if (bucket == EarningsBucket.expected)
                                        Text(
                                          l.earningsExpectedNote,
                                          style: text.bodySmall?.copyWith(
                                            color: c.textTertiary,
                                          ),
                                        ),
                                    ],
                                  ),
                                ),
                                const SizedBox(width: AppSpace.md),
                                ConstrainedBox(
                                  constraints: BoxConstraints(
                                    maxWidth: maxAmount,
                                  ),
                                  child: FittedBox(
                                    fit: BoxFit.scaleDown,
                                    alignment: AlignmentDirectional.centerEnd,
                                    child: MoneyText(
                                      amount,
                                      semanticPrefix: _bucketLabel(l, bucket),
                                    ),
                                  ),
                                ),
                              ],
                            );
                          },
                        ),
                      ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _PayoutItemCard extends StatelessWidget {
  const _PayoutItemCard({required this.item});

  final PayoutListItem item;

  @override
  Widget build(BuildContext context) {
    final l = L.of(context);
    final c = context.colors;
    final text = Theme.of(context).textTheme;
    final locale = Localizations.localeOf(context);

    final mobile = item.mobile;
    final displayState = mobile?.displayState ?? PayoutDisplayState.unknown;
    final rail = mobile?.rail ?? PayoutRail.unknown;
    final stateCopy = payoutDisplayStateCopy(context, displayState);
    final dzdAmount = mobile?.dzdAmount;
    final isDzd = dzdAmount != null && dzdAmount > 0;
    final fxRate = mobile?.formattedFxRate;
    final blockingCopy = payoutBlockingReasonLabel(
      context,
      mobile?.blockingReason,
    );

    return AppCard(
      onTap: () =>
          context.openPayoutDetail(mobile?.reference ?? item.reference),
      accent: displayState == PayoutDisplayState.needsAttention
          ? StatusTone.bad
          : (displayState == PayoutDisplayState.protectionActive
                ? StatusTone.waiting
                : null),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (item.trackingNumber != null) ...[
            TrackingNumberView(number: item.trackingNumber, dense: true),
            const SizedBox(height: AppSpace.sm),
          ],
          Wrap(
            spacing: AppSpace.md,
            runSpacing: AppSpace.xs,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              MoneyText(
                mobile?.canonicalEurAmount ?? item.amountEur,
                semanticPrefix: l.moneyYourEarnings,
              ),
              StatusPill(
                label: stateCopy.label,
                tone: stateCopy.tone,
                icon: stateCopy.icon,
                compact: true,
              ),
            ],
          ),
          if (isDzd) ...[
            const SizedBox(height: AppSpace.xs),
            Wrap(
              spacing: AppSpace.sm,
              runSpacing: AppSpace.xs,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                MoneyText(Money.minor(dzdAmount, 'DZD', 0)),
                if (fxRate != null)
                  Text(
                    l.payoutRateLabel(dzdRateEquation(context, fxRate)),
                    style: text.bodySmall?.copyWith(color: c.textSecondary),
                  ),
              ],
            ),
          ],
          const SizedBox(height: AppSpace.sm),
          Wrap(
            spacing: AppSpace.xs,
            runSpacing: AppSpace.xs,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Icon(
                rail == PayoutRail.stripeEur
                    ? Icons.credit_card_rounded
                    : Icons.account_balance_rounded,
                size: AppIconSize.small,
                color: c.textTertiary,
              ),
              Text(
                payoutRailLabel(context, rail),
                style: text.bodySmall?.copyWith(color: c.textSecondary),
              ),
              if (item.createdAt != null)
                Text(
                  LocaleFormats.fullDate(locale, item.createdAt!),
                  style: text.bodySmall?.copyWith(color: c.textSecondary),
                ),
            ],
          ),
          if (blockingCopy != null && blockingCopy.isNotEmpty) ...[
            const SizedBox(height: AppSpace.sm),
            Text(
              blockingCopy,
              style: text.bodySmall?.copyWith(color: c.danger),
            ),
          ],
        ],
      ),
    );
  }
}
