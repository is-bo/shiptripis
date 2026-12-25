/// "It arrived": the trip as a finished ticket, what happens next, and the
/// Earth under it.
///
/// Both people get the page, from the delivery and straight after the
/// recipient's code went through. The sender is asked how it went. The
/// traveler sees what they earned and when it is theirs: a server amount and a
/// server date, never "paid" before it is.
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/format/sentences.dart';
import '../../app/router.dart';
import '../../core/format/locale_formats.dart';
import '../../core/money/local_prices.dart';
import '../../core/session/session.dart';
import '../../design/components/codes.dart';
import '../../design/components/money.dart';
import '../../design/components/primitives.dart';
import '../../design/components/status.dart';
import '../../design/components/trip.dart';
import '../../design/earth.dart';
import '../../design/identity.dart';
import '../../design/layout/app_scaffold.dart';
import '../../design/tokens.dart';
import '../../design/typography.dart';
import '../../domain/deal.dart';
import '../../domain/delivery_request.dart' show ItemCategory;
import '../../domain/money_perspective.dart';
import '../../domain/progress.dart';
import '../../domain/trip_position.dart';
import '../../l10n/app_localizations.dart';
import '../common/delivery_card.dart';
import '../common/next_step.dart';
import '../problems/problem_widgets.dart' show showDeliveryHelp;
import 'code_page.dart' show handoverCodeLength;
import 'deal_parts.dart';

class ArrivedPage extends ConsumerWidget {
  const ArrivedPage({
    required this.deal,
    required this.isSender,
    required this.onDone,
    required this.onDetails,
    super.key,
  });

  final Deal deal;
  final bool isSender;
  final VoidCallback onDone;
  final VoidCallback onDetails;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = L.of(context);
    final locale = Localizations.localeOf(context);
    final c = context.colors;
    final text = Theme.of(context).textTheme;
    final name = otherPerson(l, deal, isSender: isSender);
    final recipient = recipientPerson(l, deal);
    final canRate = deal.ratings?.canRate ?? deal.attention?.canRate ?? false;
    final at = deal.deliveryConfirmedAt;
    final zone = deal.route?.legs.lastOrNull?.destination?.timeZone;
    final me = firstNameOf(
      ref.watch(accountProvider.select((account) => account?.fullName)),
    );

    final String title;
    final String subtitle;
    if (isSender) {
      title = l.arrivedTitle;
      subtitle = at == null
          ? l.deliveryConfirmedBody
          : asSentence(
              personSentence(
                l.arrivedGiven(
                  name,
                  recipient,
                  LocaleFormats.dayMonth(locale, at, zone: zone),
                  LocaleFormats.time(locale, at, zone: zone),
                ),
              ),
            );
    } else {
      title = me.isEmpty ? l.arrivedWellDoneNoName : l.arrivedWellDone(me);
      subtitle = asSentence(l.arrivedHasIt(recipient));
    }

    // On a short page these follow the news, so the button leaves room for it.
    final short = isShortPage(context);
    Widget links(Color color) => Wrap(
      alignment: WrapAlignment.center,
      children: [
        QuietLink(label: l.dealDetails, color: color, onPressed: onDetails),
        if (deal.status != DealStatus.completed)
          QuietLink(
            label: l.dealHavingProblem,
            color: color,
            onPressed: () => showDeliveryHelp(context, deal),
          ),
        if (!isSender && canRate)
          QuietLink(
            label: l.nextActionRate,
            color: color,
            onPressed: () => context.openRate(deal.id),
          ),
      ],
    );

    return EarthPage(
      action: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          AppButton(
            label: isSender ? l.actionDone : l.handoverBackToTripAction,
            variant: AppButtonVariant.hero,
            onPressed: onDone,
          ),
          if (!short) ...[
            const SizedBox(height: AppSpace.sm),
            links(c.onBrand),
          ],
        ],
      ),
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          AppSpace.gutter,
          MediaQuery.paddingOf(context).top + AppSpace.lg,
          AppSpace.gutter,
          AppSpace.sm,
        ),
        child: Column(
          children: [
            Entrance(
              child: _Ticket(deal: deal, recipient: recipient),
            ),
            const SizedBox(height: AppSpace.xxl),
            Semantics(
              header: true,
              liveRegion: true,
              child: Text(
                title,
                textAlign: TextAlign.center,
                style: text.displaySmall,
              ),
            ),
            const SizedBox(height: AppSpace.xs),
            Text(
              subtitle,
              textAlign: TextAlign.center,
              style: text.bodyLarge?.copyWith(color: c.textSecondary),
            ),
            if (isSender && canRate) ...[
              const SizedBox(height: AppSpace.lg),
              Text(
                l.arrivedHow(name),
                textAlign: TextAlign.center,
                style: text.titleSmall,
              ),
              const SizedBox(height: AppSpace.xs),
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  for (var score = 1; score <= 5; score++)
                    IconButton(
                      padding: const EdgeInsets.all(AppSpace.xs),
                      tooltip: l.ratingScoreLabel(score),
                      onPressed: () => context.openRate(deal.id, score: score),
                      icon: Icon(
                        Icons.star_outline_rounded,
                        size: 38,
                        color: c.star,
                      ),
                    ),
                ],
              ),
            ],
            if (!isSender) _Earned(deal: deal),
            if (short) links(c.info),
          ],
        ),
      ),
    );
  }
}

/// When the traveler is paid, by the later of the server's two constraints.
String _payoutNote(BuildContext context, Deal deal) {
  final l = L.of(context);
  if (deal.status == DealStatus.completed) return l.dealExplainCompleted;
  final from =
      deal.protection?.payoutFloor?.payoutEligibleFrom ??
      deal.protection?.protectionEndsAt ??
      deal.protectionEndsAt;
  return from == null
      ? l.deliveryPayoutAfterProtectionPending
      : l.deliveryPayoutAfterProtection(
          LocaleFormats.dateTime(Localizations.localeOf(context), from),
        );
}

/// What the traveler gets for it, and when.
class _Earned extends StatelessWidget {
  const _Earned({required this.deal});

  final Deal deal;

  @override
  Widget build(BuildContext context) {
    final l = L.of(context);
    final c = context.colors;
    final amount =
        deal.terms?.totalFor(MoneyPerspective.traveler) ??
        deal.payoutSummary?.canonicalEurAmount ??
        deal.protection?.payout?.amount;
    return Column(
      children: [
        if (amount != null) ...[
          const SizedBox(height: AppSpace.sm),
          MoneyText(
            amount,
            side: MoneySide.earns,
            showEuros: true,
            alignment: CrossAxisAlignment.center,
            color: c.success,
            size: AppTypography.moment,
            weight: 700,
            semanticPrefix: l.moneyTotalYouReceive,
          ),
        ],
        const SizedBox(height: AppSpace.xs),
        if (deal.hasActiveDispute)
          InfoNotice(
            message: l.payoutFrozenBody,
            tone: StatusTone.progress,
            icon: Icons.pause_circle_outline_rounded,
          )
        else
          Text(
            _payoutNote(context, deal),
            textAlign: TextAlign.center,
            style: Theme.of(
              context,
            ).textTheme.bodyMedium?.copyWith(color: c.textSecondary),
          ),
      ],
    );
  }
}

/// The moment the recipient's code is accepted: the traveler has been holding
/// the parcel until now, and this page says to give it. Shown once, right after
/// the code was typed; opened later, the delivery shows [ArrivedPage].
class CodeAcceptedPage extends StatelessWidget {
  const CodeAcceptedPage({
    required this.deal,
    required this.code,
    required this.onDone,
    super.key,
  });

  final Deal deal;

  /// What the traveler just typed. The server never sends it.
  final String code;
  final VoidCallback onDone;

  @override
  Widget build(BuildContext context) {
    final l = L.of(context);
    final text = Theme.of(context).textTheme;
    // The same green in light and dark.
    const palette = AppColorScheme.light;
    return AppScaffold(
      background: palette.success,
      footer: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          AppButton(
            label: l.actionDone,
            variant: AppButtonVariant.hero,
            onPressed: onDone,
          ),
          const SizedBox(height: AppSpace.sm),
          Text(
            _payoutNote(context, deal),
            textAlign: TextAlign.center,
            style: text.bodyMedium?.copyWith(color: palette.successSoft),
          ),
        ],
      ),
      body: ListView(
        padding: AppScrollPadding.pageWithFooter(context, top: AppSpace.x3l),
        children: [
          Center(
            child: ExcludeSemantics(
              child: Container(
                width: 76,
                height: 76,
                decoration: BoxDecoration(
                  color: palette.onBrand,
                  shape: BoxShape.circle,
                ),
                child: Icon(
                  Icons.check_rounded,
                  size: 44,
                  color: palette.success,
                ),
              ),
            ),
          ),
          const SizedBox(height: AppSpace.xxl),
          Semantics(
            header: true,
            liveRegion: true,
            child: Text(
              l.codeAcceptedTitle,
              textAlign: TextAlign.center,
              style: text.displaySmall?.copyWith(color: palette.onBrand),
            ),
          ),
          const SizedBox(height: AppSpace.xs),
          Text(
            personSentence(l.codeAcceptedGive(recipientPerson(l, deal))),
            textAlign: TextAlign.center,
            style: text.bodyLarge?.copyWith(color: palette.successSoft),
          ),
          const SizedBox(height: AppSpace.xxl),
          CodeTiles(length: handoverCodeLength, text: code, accepted: true),
          const SizedBox(height: AppSpace.lg),
          Center(
            child: QuietLink(
              label: l.dealHavingProblem,
              color: palette.onBrand,
              onPressed: () => showDeliveryHelp(context, deal),
            ),
          ),
        ],
      ),
    );
  }
}

/// The whole trip, from the first place to the last, ticked at its end.
class _Ticket extends StatelessWidget {
  const _Ticket({required this.deal, required this.recipient});

  final Deal deal;
  final String recipient;

  @override
  Widget build(BuildContext context) {
    final l = L.of(context);
    final locale = Localizations.localeOf(context);
    final c = context.colors;
    final text = Theme.of(context).textTheme;
    final (from, to) = dealRouteLabels(deal);
    final legs = deal.route?.legs ?? const <DealRouteLeg>[];
    final first = legs.firstOrNull;
    final last = legs.lastOrNull;
    final departedAt = first == null
        ? null
        : legTime(first, deal.tracking, ProgressKind.departed);
    final landedAt = last == null
        ? null
        : deal.tracking
                  .where((leg) => leg.legId == last.legId)
                  .firstOrNull
                  ?.event(ProgressKind.arrived)
                  ?.confirmedAt ??
              legTime(last, deal.tracking, ProgressKind.arrived);
    String? time(DateTime? at, DealRouteEndpoint? place) => at == null
        ? null
        : LocaleFormats.time(locale, at, zone: place?.timeZone);
    final day = departedAt ?? deal.deliveryConfirmedAt;

    final delivered = StatusPill(
      label: l.dealStatusDeliveryConfirmed,
      tone: StatusTone.good,
      icon: Icons.check_rounded,
      compact: true,
    );
    // Large words need the whole line, so the pill goes under them.
    final large = MediaQuery.textScalerOf(context).scale(1) > 1.2;
    return TicketCard(
      topColor: c.moneyCard,
      top: TripArc(
        arrived: true,
        head: Row(
          children: [
            Icon(
              switch (first?.mode) {
                TransportMode.drive => Icons.directions_car_outlined,
                TransportMode.sea => Icons.directions_boat_outlined,
                TransportMode.flight => Icons.flight_takeoff_rounded,
                _ => Icons.route_outlined,
              },
              size: AppIconSize.medium,
              color: c.accent,
            ),
            const SizedBox(width: AppSpace.sm),
            if (day != null)
              Flexible(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    LocaleFormats.dayMonth(
                      locale,
                      day,
                      zone: first?.origin?.timeZone,
                    ),
                    style: text.titleSmall?.copyWith(color: c.onBrand),
                  ),
                ),
              ),
          ],
        ),
        from: TripEnd(
          place: from ?? '',
          countryCode: first?.origin?.countryCode,
          time: time(departedAt, first?.origin),
        ),
        to: TripEnd(
          place: to ?? '',
          countryCode: last?.destination?.countryCode,
          time: time(landedAt, last?.destination),
        ),
      ),
      bottom: Row(
        children: [
          ParcelThumb(
            requestId: deal.deliveryRequestId,
            category: deal.parcel?.category ?? ItemCategory.unknown,
            size: 48,
          ),
          const SizedBox(width: AppSpace.md),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  dealParcelName(l, deal),
                  style: text.titleSmall,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
                Text(
                  personSentence(l.arrivedGivenTo(recipient)),
                  style: text.bodySmall?.copyWith(color: c.textSecondary),
                ),
                if (large) ...[const SizedBox(height: AppSpace.sm), delivered],
              ],
            ),
          ),
          if (!large) ...[const SizedBox(width: AppSpace.sm), delivered],
        ],
      ),
    );
  }
}
