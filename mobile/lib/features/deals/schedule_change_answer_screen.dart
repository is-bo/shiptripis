/// A sender's view of new times: old against new, and "Yes" or "No".
///
/// Whether this person is asked (`can_answer`), whether the parcel is already
/// collected (`informed`) and which actions then exist (`actions`) are the
/// server's. Declining does not cancel anything: it makes a later
/// cancellation the traveler's doing, and the amounts shown are the server's
/// cancellation quote, read after the decline stands.
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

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
import '../../design/components/route.dart';
import '../../design/components/sheets.dart';
import '../../design/components/status.dart';
import '../../design/layout/app_scaffold.dart';
import '../../design/tokens.dart';
import '../../design/typography.dart';
import '../../domain/cancellation.dart';
import '../../domain/deal.dart' show DealRoute;
import '../../domain/schedule_change.dart';
import '../../l10n/app_localizations.dart';
import '../common/formatters.dart';
import '../journeys/schedule_change_widgets.dart';
import '../problems/problem_widgets.dart';
import 'deal_parts.dart';

final _quoteAfterDeclineProvider = FutureProvider.autoDispose
    .family<CancellationQuote, int>((ref, dealId) async {
      final repo = ref.watch(dealRepositoryProvider);
      return repo.cancellationQuote(dealId, cancelToken: cancelOnDispose(ref));
    });

class ScheduleChangeAnswerScreen extends ConsumerStatefulWidget {
  const ScheduleChangeAnswerScreen({required this.dealId, super.key});

  final int dealId;

  @override
  ConsumerState<ScheduleChangeAnswerScreen> createState() =>
      _ScheduleChangeAnswerScreenState();
}

class _ScheduleChangeAnswerScreenState
    extends ConsumerState<ScheduleChangeAnswerScreen> {
  bool _busy = false;
  String? _error;

  Future<void> _answer({required bool accept}) async {
    final l = L.of(context);
    if (!accept) {
      final confirmed = await confirmAction(
        context,
        title: l.scheduleDeclineConfirmTitle,
        body: l.scheduleDeclineConfirmBody,
        confirmLabel: l.scheduleDeclineConfirmAction,
        cancelLabel: l.scheduleDeclineKeep,
      );
      if (!confirmed || !mounted) return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await ref
          .read(dealRepositoryProvider)
          .answerScheduleChange(widget.dealId, accept: accept);
      if (!mounted) return;
      ref
        ..invalidate(dealScheduleChangeProvider(widget.dealId))
        ..invalidate(dealDetailProvider(widget.dealId))
        // The quote now reflects the answer.
        ..invalidate(_quoteAfterDeclineProvider(widget.dealId));
      AppSnack.success(
        context,
        accept ? l.scheduleAcceptedSnack : l.scheduleDeclinedSnack,
      );
    } on ApiException catch (error) {
      if (!mounted) return;
      // The change may have applied, been withdrawn or the parcel collected
      // since this screen loaded: show what is true now.
      ref.invalidate(dealScheduleChangeProvider(widget.dealId));
      setState(() {
        _error =
            _answerFailure(l, error) ?? describeFailure(context, error).body;
      });
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  String? _answerFailure(L l, ApiException error) {
    if (error.kind == ApiFailureKind.offline ||
        error.kind == ApiFailureKind.timeout) {
      return l.scheduleErrorOffline;
    }
    return switch (error.code.raw) {
      'schedule_change_not_pending' ||
      'schedule_change_not_found' => l.scheduleErrorNotWaiting,
      'schedule_change_answer_not_needed' => l.scheduleErrorNoAnswerNeeded,
      _ => null,
    };
  }

  @override
  Widget build(BuildContext context) {
    final l = L.of(context);
    final change = ref.watch(dealScheduleChangeProvider(widget.dealId));
    final paidRate = ref
        .watch(dealDetailProvider(widget.dealId))
        .value
        ?.paidRate;
    final loaded = change.value;

    return LocalMoney.paid(
      rate: paidRate,
      child: AppScaffold(
        topBar: AppTopBar(
          title: l.scheduleAnswerTitle,
          showBack: true,
          showTitle: loaded == null && change.hasValue,
        ),
        body: RefreshIndicator(
          onRefresh: () async =>
              ref.invalidate(dealScheduleChangeProvider(widget.dealId)),
          child: AsyncView<SenderScheduleChange?>(
            value: change,
            onRetry: () =>
                ref.invalidate(dealScheduleChangeProvider(widget.dealId)),
            loading: () => ListView(
              padding: AppScrollPadding.page(context),
              children: const [SkeletonDetail()],
            ),
            data: (data) {
              if (data == null) {
                return ListView(
                  padding: AppScrollPadding.page(context),
                  children: [
                    AppEmptyState(
                      title: l.scheduleNoneTitle,
                      body: l.scheduleNoneBody,
                      icon: Icons.event_available_outlined,
                    ),
                  ],
                );
              }
              return ListView(
                padding: AppScrollPadding.pageWithFooter(context),
                children: [
                  _Body(change: data, dealId: widget.dealId, error: _error),
                ],
              );
            },
          ),
        ),
        footer: loaded != null && loaded.canAnswer
            ? _Footer(change: loaded, busy: _busy, onAnswer: _answer)
            : null,
      ),
    );
  }
}

/// "Yes" is the primary action, "No" sits beside it with the same target but a
/// quieter style. Changing a mind is allowed while it waits, so each button
/// names the other answer when one is already given.
class _Footer extends StatelessWidget {
  const _Footer({
    required this.change,
    required this.busy,
    required this.onAnswer,
  });

  final SenderScheduleChange change;
  final bool busy;
  final Future<void> Function({required bool accept}) onAnswer;

  @override
  Widget build(BuildContext context) {
    final l = L.of(context);
    final accepted = change.consent == ConsentState.accepted;
    final declined = change.consent == ConsentState.declined;
    final yes = AppButton(
      label: declined ? l.scheduleAcceptInstead : l.scheduleAcceptAction,
      isLoading: busy,
      onPressed: () => onAnswer(accept: true),
    );
    final no = AppButton(
      label: accepted ? l.scheduleDeclineInstead : l.scheduleDeclineAction,
      variant: AppButtonVariant.outline,
      onPressed: busy ? null : () => onAnswer(accept: false),
    );
    if (accepted) return no;
    if (declined) return yes;
    if (MediaQuery.textScalerOf(context).scale(1) > 1.2) {
      return Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          yes,
          const SizedBox(height: AppSpace.sm),
          no,
        ],
      );
    }
    return Row(
      children: [
        Expanded(flex: 4, child: no),
        const SizedBox(width: AppSpace.md),
        Expanded(flex: 9, child: yes),
      ],
    );
  }
}

class _Body extends ConsumerWidget {
  const _Body({
    required this.change,
    required this.dealId,
    required this.error,
  });

  final SenderScheduleChange change;
  final int dealId;
  final String? error;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = L.of(context);
    final locale = Localizations.localeOf(context);
    final text = Theme.of(context).textTheme;
    final c = context.colors;
    // Who is asking, when the delivery this page was opened from is loaded.
    final deal = ref.watch(dealDetailProvider(dealId)).value;
    final traveler = deal?.counterparty;
    final name = deal == null
        ? l.dealTheTraveler
        : otherPerson(l, deal, isSender: true);

    // What happened, for every state but the open question.
    final (headline, state) = switch ((
      change.informed,
      change.status,
      change.consent,
    )) {
      (true, _, _) => (l.scheduleInformedHeadline, l.scheduleInformedBody),
      (_, ScheduleChangeStatus.applied, _) => (
        l.scheduleAppliedHeadline,
        l.scheduleAppliedBody,
      ),
      (_, ScheduleChangeStatus.withdrawn, _) => (
        l.scheduleWithdrawnHeadline,
        l.scheduleWithdrawnBody,
      ),
      (_, _, ConsentState.accepted) => (
        l.scheduleYouAcceptedHeadline,
        l.scheduleDealAcceptedBody,
      ),
      (_, _, ConsentState.declined) => (
        l.scheduleYouDeclinedHeadline,
        l.scheduleDealDeclinedBody,
      ),
      _ => (l.scheduleNeedsNewTime(name), null),
    };
    final said = change.reason.trim();
    final deadline = change.deadlineAt;
    final arrives = change.arrivalAfter;
    // The server gives no reasons for a parcel that is already with the
    // traveler, so the two times it sends are compared as well.
    final late =
        change.reasons.contains(ChangeReason.deadline) ||
        (deadline != null && arrives != null && arrives.isAfter(deadline));
    final changedLegs = change.legs.where((leg) => leg.changed);
    final muted = text.bodyLarge?.copyWith(color: c.textSecondary);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (traveler != null) ...[
          Center(
            child: AppAvatar(
              initials: initialsFor(traveler.name),
              name: traveler.name,
              photo: traveler.photo,
              size: 76,
            ),
          ),
          const SizedBox(height: AppSpace.lg),
        ],
        Semantics(
          header: true,
          child: Text(
            asSentence(headline),
            textAlign: TextAlign.center,
            style: text.headlineLarge,
          ),
        ),
        if (state != null) ...[
          const SizedBox(height: AppSpace.sm),
          Text(state, textAlign: TextAlign.center, style: muted),
        ],
        if (said.isNotEmpty) ...[
          const SizedBox(height: AppSpace.sm),
          Text(
            l.scheduleQuote(said),
            textAlign: TextAlign.center,
            style: muted,
          ),
        ],
        const SizedBox(height: AppSpace.xxl),
        _NewTimes(change: change, name: name, route: deal?.route),

        if (deadline != null) ...[
          const SizedBox(height: AppSpace.lg),
          InfoNotice(
            title: late ? l.scheduleTooLate : l.scheduleStillOnTime,
            message: l.scheduleYouNeedIt(
              LocaleFormats.dateTime(
                locale,
                deadline,
                zone: change.deliveryTimeZone,
              ),
            ),
            tone: late ? StatusTone.action : StatusTone.good,
            icon: late
                ? Icons.event_busy_outlined
                : Icons.check_circle_outline_rounded,
          ),
        ],
        if (!change.informed)
          for (final reason in change.reasons)
            if (reason != ChangeReason.deadline) ...[
              const SizedBox(height: AppSpace.md),
              HintLine(
                text: changeReasonText(l, reason),
                icon: Icons.schedule_rounded,
              ),
            ],
        if (state == null) ...[
          const SizedBox(height: AppSpace.md),
          HintLine(text: l.scheduleIfYouSayNo),
        ],

        if (changedLegs.length > 1) ...[
          SectionHeader(title: l.scheduleLegsTitle),
          AppCard(child: LegChangeList(legs: change.legs)),
        ],

        if (error != null) ...[
          const SizedBox(height: AppSpace.lg),
          InfoNotice(
            message: error!,
            tone: StatusTone.bad,
            icon: Icons.error_outline_rounded,
          ),
        ],

        if (change.declinedAndWaiting) _DeclinedConsequence(dealId: dealId),

        if (change.informed && change.actions.isNotEmpty)
          _InformedActions(dealId: dealId, actions: change.actions),
      ],
    );
  }
}

/// The parcel's own way with its old hours struck through over the new ones,
/// each on the clock of the city where it happens.
class _NewTimes extends StatelessWidget {
  const _NewTimes({
    required this.change,
    required this.name,
    required this.route,
  });

  final SenderScheduleChange change;
  final String name;

  /// The flags of the two ends, when the delivery is loaded.
  final DealRoute? route;

  @override
  Widget build(BuildContext context) {
    final l = L.of(context);
    final first = change.legs.firstOrNull;
    final last = change.legs.lastOrNull;
    // The hand over is when the traveler leaves, unless they set another time.
    final leaves = first != null && change.pickupBefore == first.departBefore;
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if ((first?.originName ?? '').isNotEmpty &&
              (last?.destinationName ?? '').isNotEmpty) ...[
            RouteSummary(
              from: first!.originName,
              to: last!.destinationName,
              fromCountry: route?.legs.firstOrNull?.origin?.countryCode,
              toCountry: route?.legs.lastOrNull?.destination?.countryCode,
              style: Theme.of(context).textTheme.titleSmall,
            ),
            const SizedBox(height: AppSpace.md),
            const Divider(),
            const SizedBox(height: AppSpace.md),
          ],
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: _Moved(
                  label: leaves
                      ? asSentence(l.scheduleLeaves(name))
                      : l.schedulePickup,
                  before: change.pickupBefore,
                  after: change.pickupAfter,
                  zone: change.pickupTimeZone,
                ),
              ),
              const SizedBox(width: AppSpace.md),
              Expanded(
                child: _Moved(
                  label: l.scheduleArrives,
                  before: change.arrivalBefore,
                  after: change.arrivalAfter,
                  zone: change.deliveryTimeZone,
                  last: true,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _Moved extends StatelessWidget {
  const _Moved({
    required this.label,
    required this.before,
    required this.after,
    required this.zone,
    this.last = false,
  });

  final String label;
  final DateTime? before;
  final DateTime? after;
  final String? zone;
  final bool last;

  @override
  Widget build(BuildContext context) {
    final locale = Localizations.localeOf(context);
    final text = Theme.of(context).textTheme;
    final quiet = text.bodySmall?.copyWith(color: context.colors.textSecondary);
    final shown = after ?? before;
    final old = before;
    final moved = old != null && after != null && old != after;
    return MergeSemantics(
      child: Column(
        crossAxisAlignment: last
            ? CrossAxisAlignment.end
            : CrossAxisAlignment.start,
        children: [
          Text(label, style: quiet, textAlign: last ? TextAlign.end : null),
          if (moved)
            Text(
              isSameDay(old, shown!, zone)
                  ? LocaleFormats.time(locale, old, zone: zone)
                  : LocaleFormats.dateTime(locale, old, zone: zone),
              style: quiet?.copyWith(decoration: TextDecoration.lineThrough),
            ),
          Text(
            shown == null ? '—' : LocaleFormats.time(locale, shown, zone: zone),
            style: AppTypography.figure(context),
          ),
          if (shown != null)
            Text(
              LocaleFormats.dayMonth(locale, shown, zone: zone),
              style: quiet,
            ),
        ],
      ),
    );
  }
}

/// What cancelling would now mean: the server's quote, read after the decline
/// stands, with the line that says whose cancellation it is.
class _DeclinedConsequence extends ConsumerWidget {
  const _DeclinedConsequence({required this.dealId});

  final int dealId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = L.of(context);
    final quote = ref.watch(_quoteAfterDeclineProvider(dealId));

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SectionHeader(title: l.scheduleIfYouCancelTitle),
        AsyncView<CancellationQuote>(
          value: quote,
          onRetry: () => ref.invalidate(_quoteAfterDeclineProvider(dealId)),
          loading: () => const SkeletonCardList(count: 1),
          error: (error) => InlineFailure(
            error: error,
            onRetry: () => ref.invalidate(_quoteAfterDeclineProvider(dealId)),
          ),
          data: (data) {
            if (!data.allowed) {
              return InfoNotice(message: l.scheduleCancelNotAvailable);
            }
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (data.isMoneyless)
                  InfoNotice(message: l.depositRefundNote)
                else ...[
                  MoneyBreakdown(
                    side: MoneySide.pays,
                    lines: [
                      if (data.collected != null)
                        MoneyLine(
                          label: l.moneyTotalPaid,
                          amount: data.collected!,
                          rate: data.collectedRate,
                        ),
                      if (data.notRefunded != null &&
                          data.notRefunded!.isPositive)
                        MoneyLine(
                          label: l.moneyNotRefunded,
                          amount: data.notRefunded!,
                          rate: data.notRefundedRate,
                        ),
                      if (data.senderRefund != null)
                        MoneyLine.total(
                          label: l.moneyRefundToYou,
                          amount: data.senderRefund!,
                          rate: data.refundRate,
                        ),
                    ],
                  ),
                  if (data.causedByTraveler) ...[
                    const SizedBox(height: AppSpace.sm),
                    Text(
                      l.scheduleCancelCountsAsTraveler,
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: context.colors.textSecondary,
                      ),
                    ),
                  ],
                ],
                const SizedBox(height: AppSpace.lg),
                AppButton(
                  label: l.dealActionCancel,
                  variant: AppButtonVariant.destructive,
                  onPressed: () => context.openCancel(dealId),
                ),
              ],
            );
          },
        ),
      ],
    );
  }
}

/// A collected parcel: the sender cannot cancel, and the server names what
/// they can do. Only the two that exist today are drawn.
class _InformedActions extends ConsumerWidget {
  const _InformedActions({required this.dealId, required this.actions});

  final int dealId;
  final List<String> actions;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = L.of(context);
    // The kinds the delivery takes now are the server's list.
    final problems = ref.watch(dealProblemsProvider(dealId)).value;
    final canReport =
        actions.contains('report_problem') &&
        problems != null &&
        problems.generalKinds.isNotEmpty;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SectionHeader(title: l.scheduleInformedActionsTitle),
        if (canReport)
          AppButton(
            label: l.problemReportAction,
            icon: Icons.report_problem_outlined,
            variant: AppButtonVariant.secondary,
            onPressed: () => showProblemSheet(context, problems: problems),
          ),
        if (canReport && actions.contains('open_dispute'))
          const SizedBox(height: AppSpace.sm),
        if (actions.contains('open_dispute'))
          AppButton(
            label: l.dealActionDispute,
            icon: Icons.gavel_rounded,
            variant: AppButtonVariant.tertiary,
            onPressed: () => context.openDisputeForm(dealId),
          ),
      ],
    );
  }
}
