/// Earnings.
///
/// The traveler's money, read from the server only. At the top sits what is on
/// its way, per currency (EUR and DZD are never added together), built from the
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
import '../../core/money/local_prices.dart';
import '../../core/money/money.dart';
import '../../core/session/session.dart';
import '../../design/components/feedback.dart';
import '../../design/components/money.dart';
import '../../design/components/navigation.dart';
import '../../design/components/primitives.dart';
import '../../design/components/status.dart';
import '../../design/layout/app_scaffold.dart';
import '../../design/tokens.dart';
import '../../domain/deal.dart';
import '../../domain/delivery_request.dart' show ItemCategory;
import '../../domain/money_perspective.dart';
import '../../domain/payout.dart';
import '../../l10n/app_localizations.dart';
import '../common/delivery_card.dart' show ParcelThumb;
import '../common/status_copy.dart';

/// The five figures an earnings overview distinguishes. Each payout and each
/// live deal lands in at most one of them.
enum EarningsBucket { paidOut, inProtection, awaitingPayout, held, expected }

@immutable
class EarningsCurrencyTotals {
  const EarningsCurrencyTotals({
    required this.currency,
    required this.buckets,
    this.onTheWay,
  });

  final String currency;
  final Map<EarningsBucket, Money> buckets;

  /// Earned and on its way: under protection, or being sent. The same payout
  /// rows as those two buckets, counted in one figure.
  final Money? onTheWay;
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
    final coming =
        (bucketSums[EarningsBucket.inProtection] ?? 0) +
        (bucketSums[EarningsBucket.awaitingPayout] ?? 0);
    if (buckets.isNotEmpty) {
      currencies.add(
        EarningsCurrencyTotals(
          currency: currency,
          buckets: buckets,
          onTheWay: coming > 0
              ? Money.minor(coming, currency, exponents[currency]!)
              : null,
        ),
      );
    }
  }
  return EarningsOverview(currencies);
}

/// Held money whose only missing piece is an account to send it to: the words
/// of the blocking reason name the account.
bool _needsAccount(PayoutListItem item) => switch (item.mobile) {
  final mobile? =>
    mobile.displayState == PayoutDisplayState.needsAttention &&
        mobile.blockingReason == 'payout_setup_required',
  null => false,
};

/// The dinar or euro money that waits for a payout account, from the whole
/// history only: a page of it could understate the sum.
Money? moneyWaitingForAccount(PayoutHistory? history, String currency) {
  if (history == null || history.hasMore) return null;
  return computeEarningsOverview(
        payouts: [
          for (final item in history.rows)
            if (_needsAccount(item)) item,
        ],
        deals: const [],
        accountId: null,
      ).currencies
      .where((totals) => totals.currency == currency)
      .firstOrNull
      ?.buckets[EarningsBucket.held];
}

/// Whether a dinar payout is still on its way or held.
bool dinarsOwed(PayoutHistory? history) =>
    history?.rows.any(
      (item) => switch (item.mobile) {
        final mobile? =>
          _settlesInDzd(mobile) &&
              mobile.displayState != PayoutDisplayState.paid &&
              mobile.displayState != PayoutDisplayState.cancelled,
        null => false,
      },
    ) ??
    false;

const _payoutCountryCurrency = <String, String>{
  'AE': 'AED',
  'CA': 'CAD',
  'CH': 'CHF',
  'CN': 'CNY',
  'GB': 'GBP',
  'MA': 'MAD',
  'QA': 'QAR',
  'SA': 'SAR',
  'TR': 'TRY',
  'US': 'USD',
};

typedef TravelerPayoutCopy = ({
  String Function(String euros) subline,
  String noteTitle,
  String noteBody,
});

/// How a euro payout reaches a traveler outside the eurozone, or null for euro
/// accounts, countries without a local currency here (DZ, TN), dinar payouts,
/// and euro readers.
TravelerPayoutCopy? travelerPayoutCopy(
  BuildContext context, {
  required EurPayoutMethod? eur,
  required bool isManualRail,
}) {
  final rate = LocalMoney.rateOf(context);
  if (rate == null) return null;
  final l = L.of(context);
  final country = (eur?.accountCountry ?? eur?.country)?.toUpperCase();
  final code = country == null ? null : _payoutCountryCurrency[country];
  if (code == null || !localCurrencyFlags.containsKey(code)) return null;
  if (isManualRail || (eur?.isManual ?? false)) {
    return (
      subline: l.earningsSentEuros,
      noteTitle: l.earningsManualNoteTitle,
      noteBody: l.earningsManualNoteBody(l.currencyWord(code)),
    );
  }
  return (
    subline: l.earningsFromEuros,
    noteTitle: l.earningsStripeNoteTitle(l.currencyWord(code)),
    noteBody: l.earningsStripeNoteBody,
  );
}

class PayoutsScreen extends ConsumerWidget {
  const PayoutsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = L.of(context);
    final historyAsync = ref.watch(payoutHistoryProvider);
    final accountId = ref.watch(accountProvider)?.id;
    final hasLocalRate = LocalMoney.rateOf(context) != null;
    final eurMethod = hasLocalRate
        ? ref.watch(payoutMethodsProvider).asData?.value.eur
        : null;
    final deals = accountId == null
        ? const <Deal>[]
        : ref.watch(currentDealsProvider).value ?? const <Deal>[];
    final past = accountId == null
        ? const <Deal>[]
        : ref.watch(historyDealsProvider).value ?? const <Deal>[];

    // With more pages still on the server the rows read so far are not the
    // whole history, so their sums are left out rather than understated; what
    // is still being carried comes from the complete live read.
    final overview = historyAsync.value == null
        ? null
        : computeEarningsOverview(
            payouts: historyAsync.value!.hasMore
                ? const <PayoutListItem>[]
                : historyAsync.value!.rows,
            deals: deals,
            accountId: accountId,
          );

    return AppScaffold(
      topBar: AppTopBar(
        title: l.earningsTitle,
        showBack: true,
        // The page opens with the sum when there is one.
        showTitle:
            overview?.currencies.every((c) => c.onTheWay == null) ?? true,
      ),
      body: RefreshIndicator(
        onRefresh: () async {
          ref.invalidate(payoutHistoryProvider);
          ref.invalidate(currentDealsProvider);
          if (hasLocalRate) ref.invalidate(payoutMethodsProvider);
        },
        child: AsyncView<PayoutHistory>(
          value: historyAsync,
          onRetry: () => ref.invalidate(payoutHistoryProvider),
          loading: () => ListView(
            padding: AppScrollPadding.page(context),
            children: const [SkeletonCardList()],
          ),
          data: (history) => _content(
            context,
            ref,
            l,
            history: history,
            overview: overview!,
            eurMethod: eurMethod,
            dealOf: {
              for (final deal in [...past, ...deals]) deal.id: deal,
            },
          ),
        ),
      ),
    );
  }

  Widget _content(
    BuildContext context,
    WidgetRef ref,
    L l, {
    required PayoutHistory history,
    required EarningsOverview overview,
    required EurPayoutMethod? eurMethod,
    required Map<int, Deal> dealOf,
  }) {
    final lead = _overview(context, l, overview, history, eurMethod);
    final tail = [
      if (history.hasMore)
        Padding(
          padding: const EdgeInsets.only(top: AppSpace.lg),
          child: _more(context, ref, l, history),
        ),
      ..._totals(context, l, overview),
      const SizedBox(height: AppSpace.sm),
      AppButton(
        label: l.earningsHowPaid,
        variant: AppButtonVariant.tertiary,
        onPressed: () => context.openPayoutMethods(),
      ),
    ];
    return CustomScrollView(
      physics: const AlwaysScrollableScrollPhysics(),
      slivers: [
        SliverPadding(
          padding: AppScrollPadding.page(context),
          sliver: SliverMainAxisGroup(
            slivers: [
              SliverList.list(children: lead),
              if (history.rows.isEmpty && !history.hasMore)
                SliverToBoxAdapter(
                  child: AppEmptyState(
                    title: l.payoutEmptyTitle,
                    body: l.payoutEmptyBody,
                    icon: Icons.payments_outlined,
                    compact: lead.isNotEmpty,
                  ),
                )
              else ...[
                SliverToBoxAdapter(
                  child: Padding(
                    padding: EdgeInsets.only(
                      top: lead.isEmpty ? 0 : AppSpace.xxl,
                      bottom: AppSpace.md,
                    ),
                    child: Text(
                      l.earningsDeliveries,
                      style: Theme.of(context).textTheme.titleSmall?.copyWith(
                        color: context.colors.textSecondary,
                      ),
                    ),
                  ),
                ),
                DecoratedSliver(
                  decoration: BoxDecoration(
                    color: context.colors.surface,
                    borderRadius: AppRadius.card,
                    boxShadow: context.elevation.card,
                  ),
                  sliver: SliverPadding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: AppSpace.lg,
                    ),
                    sliver: SliverList.separated(
                      itemCount: history.rows.length,
                      separatorBuilder: (_, _) => const Divider(height: 1),
                      itemBuilder: (context, index) {
                        final item = history.rows[index];
                        return _PayoutRow(item, deal: dealOf[item.dealId]);
                      },
                    ),
                  ),
                ),
              ],
              SliverList.list(children: tail),
            ],
          ),
        ),
      ],
    );
  }

  Widget _more(
    BuildContext context,
    WidgetRef ref,
    L l,
    PayoutHistory history,
  ) {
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
  }

  /// What is coming, per currency: the first on the navy card, any other under
  /// it, then money that waits for something. EUR and DZD are never added
  /// together.
  List<Widget> _overview(
    BuildContext context,
    L l,
    EarningsOverview overview,
    PayoutHistory history,
    EurPayoutMethod? eurMethod,
  ) {
    final locale = Localizations.localeOf(context);
    final coming = [
      for (final totals in overview.currencies)
        if (totals.onTheWay != null) totals,
    ];
    final hasUnpaidEur = overview.currencies.any(
      (totals) =>
          totals.currency == 'EUR' &&
          totals.buckets.keys.any((b) => b != EarningsBucket.paidOut),
    );
    final payoutCopy = hasUnpaidEur
        ? travelerPayoutCopy(
            context,
            eur: eurMethod,
            isManualRail: history.rows.any(
              (row) =>
                  row.mobile?.rail == PayoutRail.manualEur &&
                  row.mobile?.displayState != PayoutDisplayState.paid,
            ),
          )
        : null;
    String caption(EarningsCurrencyTotals totals) => [
      if (totals.buckets[EarningsBucket.awaitingPayout] case final money?)
        l.earningsLineComing(money.textFor(context, MoneySide.earns)),
      if (totals.buckets[EarningsBucket.inProtection] case final money?)
        l.earningsLineProtected(money.textFor(context, MoneySide.earns)),
    ].join('\n');

    final rows = [
      for (final totals in coming.skip(1))
        AppRow(
          icon: Icons.payments_outlined,
          title: totals.onTheWay!.textFor(context, MoneySide.earns),
          subtitle: caption(totals),
          trailing: const SizedBox.shrink(),
        ),
      for (final totals in overview.currencies)
        if (totals.buckets[EarningsBucket.held] case final money?)
          _heldRow(context, l, totals.currency, money, history),
    ];
    final first = coming.firstOrNull;
    return [
      if (first != null)
        first.currency == 'EUR'
            ? MoneyHero(
                label: l.earningsOnTheWay,
                amount: first.onTheWay!,
                side: MoneySide.earns,
                subline: payoutCopy?.subline(first.onTheWay!.format(locale)),
                caption: caption(first),
              )
            : MoneyHero.exact(
                label: l.earningsOnTheWay,
                amount: first.onTheWay!,
                caption: caption(first),
              ),
      if (payoutCopy != null) ...[
        if (first != null) const SizedBox(height: AppSpace.md),
        InfoNotice(
          title: payoutCopy.noteTitle,
          message: payoutCopy.noteBody,
          tone: StatusTone.progress,
          icon: Icons.account_balance_outlined,
        ),
      ],
      if (rows.isNotEmpty) ...[
        if (first != null || payoutCopy != null)
          const SizedBox(height: AppSpace.md),
        AppRowCard(children: rows),
      ],
    ];
  }

  Widget _heldRow(
    BuildContext context,
    L l,
    String currency,
    Money money,
    PayoutHistory history,
  ) {
    final waiting = moneyWaitingForAccount(history, currency);
    final reasons = {
      for (final item in history.rows)
        if (item.mobile case final mobile?
            when mobile.displayState == PayoutDisplayState.needsAttention &&
                (_settlesInDzd(mobile) ? 'DZD' : 'EUR') == currency)
          payoutBlockingReasonLabel(context, mobile.blockingReason) ??
              l.payoutStatusNeedsAttention,
    };
    return AppRow(
      icon: Icons.payments_outlined,
      title: money.textFor(context, MoneySide.earns),
      subtitle: waiting == money && currency == 'DZD'
          ? l.earningsNeedsCcp
          : reasons.length == 1
          ? reasons.single
          : l.payoutStatusNeedsAttention,
      subtitleColor: context.colors.attention,
      onTap: () => context.openPayoutMethods(
        focus: waiting == null
            ? null
            : currency == 'DZD'
            ? PayoutRail.manualDzd
            : PayoutRail.stripeEur,
      ),
    );
  }

  /// What is already paid, and what the parcels carried now will bring.
  List<Widget> _totals(BuildContext context, L l, EarningsOverview overview) {
    List<Money> sums(EarningsBucket bucket) => [
      for (final totals in overview.currencies) ?totals.buckets[bucket],
    ];

    final expected = sums(EarningsBucket.expected);
    final paid = sums(EarningsBucket.paidOut);
    if (expected.isEmpty && paid.isEmpty) return const [];
    Widget row(String title, List<Money> amounts, {String? note}) {
      final beside = hasRoomBeside(context);
      final align = beside ? CrossAxisAlignment.end : CrossAxisAlignment.start;
      final style = Theme.of(context).textTheme.titleSmall;
      final value = amounts.length == 1
          ? MoneyText(
              amounts.single,
              side: MoneySide.earns,
              showEuros: true,
              alignment: align,
              style: style,
              semanticPrefix: title,
            )
          : Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: align,
              children: [
                for (final amount in amounts)
                  MoneyText(
                    amount,
                    side: MoneySide.earns,
                    showEuros: true,
                    alignment: align,
                    style: style,
                    semanticPrefix: title,
                  ),
              ],
            );
      return AppRow(
        title: title,
        subtitle: note,
        trailing: beside ? value : null,
        detail: beside ? null : value,
      );
    }

    return [
      const SizedBox(height: AppSpace.lg),
      AppRowCard(
        children: [
          if (expected.isNotEmpty)
            row(l.earningsExpected, expected, note: l.earningsExpectedNote),
          if (paid.isNotEmpty) row(l.earningsPaidSoFar, paid),
        ],
      ),
    ];
  }
}

bool _settlesInDzd(PayoutMobile mobile) =>
    mobile.settlementCurrency?.toUpperCase() == 'DZD' ||
    (mobile.settlementCurrency == null && (mobile.dzdAmount ?? 0) > 0);

/// One delivery's money: who, when, how much. The rate, the account and the
/// reference are on its own page.
class _PayoutRow extends StatelessWidget {
  const _PayoutRow(this.item, {required this.deal});

  final PayoutListItem item;

  /// The delivery it pays for, when the member's own lists still hold it.
  final Deal? deal;

  @override
  Widget build(BuildContext context) {
    final l = L.of(context);
    final c = context.colors;
    final locale = Localizations.localeOf(context);
    final mobile = item.mobile;
    final state = mobile?.displayState ?? PayoutDisplayState.unknown;
    final copy = payoutDisplayStateCopy(context, state);
    String day(DateTime at) => LocaleFormats.dayMonth(locale, at);

    final when = switch (state) {
      PayoutDisplayState.protectionActive =>
        switch (mobile?.earliestReleaseAt ?? mobile?.protectionEndsAt) {
          final at? => l.earningsHeldUntil(day(at)),
          null => copy.label,
        },
      PayoutDisplayState.paid => switch (mobile?.paidAt ?? item.paidAt) {
        final at? => l.earningsPaidOn(day(at)),
        null => copy.label,
      },
      PayoutDisplayState.sent => switch (mobile?.sentAt) {
        final at? => l.earningsSentOn(day(at)),
        null => copy.label,
      },
      _ => copy.label,
    };
    final blocked = state != PayoutDisplayState.needsAttention
        ? null
        : _needsAccount(item) && _settlesInDzd(mobile!)
        ? l.earningsNeedsCcp
        : payoutBlockingReasonLabel(context, mobile?.blockingReason);
    final dzd = mobile?.dzdAmount ?? 0;
    final amount = mobile != null && _settlesInDzd(mobile) && dzd > 0
        ? Money.minor(dzd, 'DZD', 0)
        : mobile?.canonicalEurAmount ?? item.amountEur;
    final name = deal?.counterparty?.name.trim() ?? '';
    final beside = hasRoomBeside(context);
    final money = MoneyText(
      amount,
      side: MoneySide.earns,
      showEuros: true,
      alignment: beside ? CrossAxisAlignment.end : CrossAxisAlignment.start,
      semanticPrefix: l.moneyYourEarnings,
    );

    return AppRow(
      leading: ParcelThumb(
        requestId: deal?.deliveryRequestId,
        category: deal?.parcel?.category ?? ItemCategory.unknown,
        size: 48,
      ),
      title: name.isNotEmpty ? name : item.trackingNumber ?? l.payoutTitle,
      subtitle: blocked ?? when,
      subtitleColor: switch (state) {
        PayoutDisplayState.needsAttention => c.attention,
        PayoutDisplayState.sent || PayoutDisplayState.processing => c.success,
        _ => null,
      },
      trailing: beside ? money : null,
      detail: beside ? null : money,
      onTap: () =>
          context.openPayoutDetail(mobile?.reference ?? item.reference),
    );
  }
}
