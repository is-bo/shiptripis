/// Payout detail screen.
///
/// Renders an authoritative view of a single payout from `GET /api/payouts/<ref>`.
/// Displays canonical EUR amount, snapshotted DZD conversion if applicable,
/// authoritative display state, parcel link, destination, reference, tracking
/// number, folded history dates, and safe blocking reasons.
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/app_state.dart';
import '../../app/router.dart';
import '../../core/api/api_exception.dart';
import '../../core/api/error_codes.dart';
import '../../core/format/locale_formats.dart';
import '../../core/money/local_prices.dart';
import '../../core/money/money.dart';
import '../../core/session/session.dart';
import '../../data/repositories.dart';
import '../../design/components/feedback.dart';
import '../../design/components/money.dart';
import '../../design/components/navigation.dart';
import '../../design/components/primitives.dart';
import '../../design/components/status.dart';
import '../../design/layout/app_scaffold.dart';
import '../../design/tokens.dart';
import '../../design/typography.dart';
import '../../domain/delivery_request.dart' show ItemCategory;
import '../../domain/payout.dart';
import '../../l10n/app_localizations.dart';
import '../common/delivery_card.dart' show ParcelThumb;
import '../common/details_fold.dart';
import '../common/formatters.dart' show routeWords;
import '../common/next_step.dart' show dealParcelName, dealRouteLabels;
import '../common/status_copy.dart';
import 'payouts_screen.dart' show travelerPayoutCopy;

class PayoutDetailScreen extends ConsumerStatefulWidget {
  const PayoutDetailScreen({required this.reference, super.key});

  final String reference;

  @override
  ConsumerState<PayoutDetailScreen> createState() => _PayoutDetailState();
}

class _PayoutDetailState extends ConsumerState<PayoutDetailScreen> {
  bool _confirming = false;

  Future<void> _confirm(PayoutDestinationChange change) async {
    final session = ref.read(accountSessionProvider);
    final detail = payoutDetailProvider(widget.reference);
    final current = ref.read(detail);
    if (_confirming ||
        session == null ||
        current.isLoading ||
        current.value?.destinationChange != change) {
      return;
    }
    setState(() => _confirming = true);
    try {
      await ref
          .read(paymentRepositoryProvider)
          .confirmPayoutDestination(widget.reference, change);
    } on Object catch (error) {
      if (!mounted || ref.read(accountSessionProvider) != session) return;
      if (error is ApiException &&
          error.code == ApiErrorCode.payoutDestinationChanged) {
        AppSnack.info(context, L.of(context).payoutRevisionChanged);
      } else {
        AppSnack.failure(context, error);
      }
    } finally {
      if (mounted) {
        setState(() => _confirming = false);
        if (ref.read(accountSessionProvider) == session) ref.invalidate(detail);
      }
    }
  }

  String? _heroDate(
    BuildContext context,
    PayoutMobile payout,
    Locale locale,
    L l,
  ) {
    final release = payout.earliestReleaseAt ?? payout.protectionEndsAt;
    return switch (payout.displayState) {
      PayoutDisplayState.paid when payout.paidAt != null =>
        LocaleFormats.fullDate(locale, payout.paidAt!),
      PayoutDisplayState.sent when payout.sentAt != null =>
        LocaleFormats.fullDate(locale, payout.sentAt!),
      PayoutDisplayState.protectionActive when release != null =>
        l.earningsHeldUntil(LocaleFormats.dayMonth(locale, release)),
      _ => null,
    };
  }

  (String, String?) _destinationWords(
    BuildContext context,
    L l,
    PayoutRail rail,
  ) => switch (rail) {
    PayoutRail.stripeEur => (l.payoutToBank, l.payoutByStripe),
    PayoutRail.manualEur => (l.payoutToBank, l.payoutByWassla),
    PayoutRail.manualDzd => (l.payoutToCcp, l.payoutRailManualDzd),
    PayoutRail.unavailable ||
    PayoutRail.unknown => (l.payoutRailLabel, payoutRailLabel(context, rail)),
  };

  @override
  Widget build(BuildContext context) {
    final reference = widget.reference;
    final l = L.of(context);
    final locale = Localizations.localeOf(context);
    final text = Theme.of(context).textTheme;

    final payoutAsync = ref.watch(payoutDetailProvider(reference));
    final hasLocalRate = LocalMoney.rateOf(context) != null;
    final eurMethod = hasLocalRate
        ? ref.watch(payoutMethodsProvider).asData?.value.eur
        : null;
    final loadedDealId = payoutAsync.asData?.value.dealId ?? 0;
    final deal = loadedDealId > 0
        ? ref.watch(dealDetailProvider(loadedDealId)).asData?.value
        : null;

    return AppScaffold(
      topBar: AppTopBar(
        title: l.payoutDetailTitle,
        showBack: true,
        showTitle: false,
      ),
      body: RefreshIndicator(
        onRefresh: () async {
          ref.invalidate(payoutDetailProvider(reference));
          if (loadedDealId > 0) {
            ref.invalidate(dealDetailProvider(loadedDealId));
          }
        },
        child: AsyncView<PayoutMobile>(
          value: payoutAsync,
          onRetry: () => ref.invalidate(payoutDetailProvider(reference)),
          loading: () => ListView(
            padding: AppScrollPadding.page(context, top: AppSpace.xs),
            children: const [SkeletonCardList()],
          ),
          data: (payout) {
            final change = payout.destinationChange;
            final stateCopy = payoutDisplayStateCopy(
              context,
              payout.displayState,
            );
            final underReview =
                change?.confirmed == true &&
                payout.displayState == PayoutDisplayState.needsAttention;
            final heroLabel = underReview
                ? l.payoutDestinationUnderReview
                : payout.displayState == PayoutDisplayState.paid
                ? l.payoutDetailPaidLabel
                : stateCopy.label;
            final dateText = _heroDate(context, payout, locale, l);
            final blockingText = payoutBlockingReasonLabel(
              context,
              payout.blockingReason,
            );
            final dzdAmount = payout.dzdAmount;
            final isDzd = dzdAmount != null && dzdAmount > 0;
            final fxRate = payout.formattedFxRate;
            final account = '\u2066${change?.maskedDestination}\u2069';
            final actions = payout.availableActions;
            final configureEur = actions.contains('configure_eur');
            final resumeEur = actions.contains('resume_eur_setup');
            final setupEurManual = actions.contains('configure_eur_manual');
            final replaceEurManual = actions.contains(
              'replace_eur_manual_profile',
            );
            final setupDzd = actions.contains('configure_dzd');
            final replaceDzd = actions.contains('replace_dzd_profile');
            final payoutCopy =
                isDzd || payout.displayState == PayoutDisplayState.paid
                ? null
                : travelerPayoutCopy(
                    context,
                    eur: eurMethod,
                    isManualRail: payout.rail == PayoutRail.manualEur,
                  );
            final (destTitle, destSubtitle) = _destinationWords(
              context,
              l,
              payout.rail,
            );
            final tracking = payout.trackingNumber?.trim();
            final hasHistory =
                payout.eligibleAt != null ||
                payout.sentAt != null ||
                payout.paidAt != null ||
                (payout.protectionEndsAt != null && payout.protectionActive);

            final (from, to) = deal == null
                ? (null, null)
                : dealRouteLabels(deal);
            final senderName = deal?.counterparty?.name.trim() ?? '';
            final parcelSubtitle = deal == null
                ? (tracking != null && tracking.isNotEmpty
                      ? '\u2066$tracking\u2069'
                      : null)
                : (senderName.isNotEmpty
                      ? l.payoutDetailFromSender(senderName)
                      : null);
            final parcelRoute =
                deal != null && (from ?? '').isNotEmpty && (to ?? '').isNotEmpty
                ? routeWords(locale, from!, to!)
                : null;

            return ListView(
              padding: AppScrollPadding.page(context, top: AppSpace.xs),
              children: [
                if (isDzd)
                  MoneyHero.exact(
                    label: heroLabel,
                    amount: Money.minor(dzdAmount, 'DZD', 0),
                    caption: [
                      payout.canonicalEurAmount.format(locale),
                      if (fxRate != null)
                        l.payoutRateLabel(dzdRateEquation(context, fxRate)),
                      ?dateText,
                    ].join(' · '),
                  )
                else
                  MoneyHero(
                    label: heroLabel,
                    amount: payout.canonicalEurAmount,
                    side: MoneySide.earns,
                    subline: payoutCopy?.subline(
                      payout.canonicalEurAmount.format(locale),
                    ),
                    caption: dateText,
                  ),

                if (payoutCopy != null) ...[
                  const SizedBox(height: AppSpace.md),
                  InfoNotice(
                    title: payoutCopy.noteTitle,
                    message: payoutCopy.noteBody,
                    tone: StatusTone.progress,
                    icon: Icons.account_balance_outlined,
                  ),
                ],

                if (change != null) ...[
                  const SizedBox(height: AppSpace.md),
                  InfoNotice(
                    message: change.confirmed
                        ? l.payoutDestinationReview(account)
                        : l.payoutDestinationQuestion(account),
                    icon: Icons.account_balance_outlined,
                    tone: change.confirmed
                        ? StatusTone.waiting
                        : StatusTone.action,
                  ),
                  if (!change.confirmed) ...[
                    const SizedBox(height: AppSpace.sm),
                    AppButton(
                      label: l.actionConfirm,
                      isLoading: _confirming,
                      onPressed: payoutAsync.isLoading || _confirming
                          ? null
                          : () => _confirm(change),
                    ),
                  ],
                ] else if (blockingText != null) ...[
                  const SizedBox(height: AppSpace.md),
                  InfoNotice(
                    message: blockingText,
                    tone:
                        payout.displayState == PayoutDisplayState.needsAttention
                        ? StatusTone.bad
                        : StatusTone.waiting,
                    icon:
                        payout.displayState == PayoutDisplayState.needsAttention
                        ? Icons.error_outline_rounded
                        : Icons.lock_clock_rounded,
                  ),
                ],

                if (change == null &&
                    (configureEur ||
                        resumeEur ||
                        setupEurManual ||
                        replaceEurManual ||
                        setupDzd ||
                        replaceDzd)) ...[
                  const SizedBox(height: AppSpace.md),
                  Text(l.payoutDetailSetupScope, style: text.bodySmall),
                  const SizedBox(height: AppSpace.sm),
                  if (configureEur || resumeEur) ...[
                    AppButton(
                      label: resumeEur
                          ? l.payoutActionResumeEur
                          : l.payoutActionSetupEur,
                      icon: Icons.euro_rounded,
                      onPressed: () => context.openPayoutMethods(
                        focus: PayoutRail.stripeEur,
                      ),
                    ),
                    const SizedBox(height: AppSpace.sm),
                  ],
                  if (setupEurManual || replaceEurManual)
                    AppButton(
                      label: setupEurManual
                          ? l.payoutActionSetupEurManual
                          : l.payoutActionReplaceEurManual,
                      icon: Icons.account_balance_rounded,
                      onPressed: () async {
                        final saved = await context.pushNamed<bool>(
                          Routes.eurManualProfileSetup,
                        );
                        if (saved == true && context.mounted) {
                          context.openPayoutMethods(
                            focus: PayoutRail.manualEur,
                          );
                        }
                      },
                    ),
                  if (setupDzd || replaceDzd)
                    AppButton(
                      label: setupDzd
                          ? l.payoutActionSetupDzd
                          : l.payoutActionReplaceDzd,
                      icon: Icons.account_balance_outlined,
                      onPressed: () async {
                        final saved = await context.pushNamed<bool>(
                          Routes.dzdProfileSetup,
                        );
                        if (saved == true && context.mounted) {
                          context.openPayoutMethods(
                            focus: PayoutRail.manualDzd,
                          );
                        }
                      },
                    ),
                ],

                if (payout.dealId > 0) ...[
                  const SizedBox(height: AppSpace.lg),
                  AppRowCard(
                    children: [
                      AppRow(
                        leading: ParcelThumb(
                          requestId: deal?.deliveryRequestId,
                          category:
                              deal?.parcel?.category ?? ItemCategory.unknown,
                          size: 48,
                        ),
                        title: deal == null
                            ? l.payoutDeliveryLabel
                            : dealParcelName(l, deal),
                        subtitle:
                            parcelSubtitle == null || parcelSubtitle.isEmpty
                            ? null
                            : parcelSubtitle,
                        detail: parcelRoute == null
                            ? null
                            : Text(
                                parcelRoute,
                                style: text.bodyMedium?.copyWith(
                                  color: context.colors.textSecondary,
                                ),
                              ),
                        onTap: () => context.openDeal(payout.dealId),
                      ),
                    ],
                  ),
                ],

                const SizedBox(height: AppSpace.lg),
                AppRowCard(
                  children: [
                    AppRow(
                      icon: Icons.account_balance_outlined,
                      title: destTitle,
                      subtitle: destSubtitle,
                    ),
                    _CopyValueRow(
                      icon: Icons.tag_rounded,
                      value: payout.reference,
                      caption: l.payoutPaymentNumberHelp,
                      copyTooltip: l.actionCopy,
                      copiedAnnouncement: l.actionCopied,
                    ),
                    if (tracking != null && tracking.isNotEmpty)
                      _CopyValueRow(
                        icon: Icons.qr_code_2_rounded,
                        value: tracking,
                        caption: l.trackingNumberLabel,
                        copyTooltip: l.trackingNumberCopy,
                        copiedAnnouncement: l.trackingNumberCopied,
                        spellOut: true,
                        useCodeStyle: true,
                      ),
                  ],
                ),

                if (hasHistory) ...[
                  const SizedBox(height: AppSpace.lg),
                  DetailsFold(
                    title: l.deliveriesFilterHistory,
                    children: [
                      if (payout.eligibleAt != null)
                        DetailRow(
                          label: l.payoutEligibleAtLabel,
                          value: Text(
                            LocaleFormats.dateTime(locale, payout.eligibleAt!),
                          ),
                        ),
                      if (payout.sentAt != null)
                        DetailRow(
                          label: l.payoutSentAtLabel,
                          value: Text(
                            LocaleFormats.dateTime(locale, payout.sentAt!),
                          ),
                        ),
                      if (payout.paidAt != null)
                        DetailRow(
                          label: l.payoutPaidAtLabel,
                          value: Text(
                            LocaleFormats.dateTime(locale, payout.paidAt!),
                          ),
                        ),
                      if (payout.protectionEndsAt != null &&
                          payout.protectionActive)
                        DetailRow(
                          label: l.payoutProtectionEndsAtLabel,
                          value: Text(
                            LocaleFormats.dateTime(
                              locale,
                              payout.protectionEndsAt!,
                            ),
                          ),
                        ),
                    ],
                  ),
                ],
              ],
            );
          },
        ),
      ),
    );
  }
}

/// An LTR machine reference or tracking number inside an [AppRowCard], with
/// an accessible copy button that confirms in place.
class _CopyValueRow extends StatefulWidget {
  const _CopyValueRow({
    required this.icon,
    required this.value,
    required this.caption,
    required this.copyTooltip,
    required this.copiedAnnouncement,
    this.spellOut = false,
    this.useCodeStyle = false,
  });

  final IconData icon;
  final String value;
  final String caption;
  final String copyTooltip;
  final String copiedAnnouncement;
  final bool spellOut;
  final bool useCodeStyle;

  @override
  State<_CopyValueRow> createState() => _CopyValueRowState();
}

class _CopyValueRowState extends State<_CopyValueRow> {
  bool _copied = false;
  Timer? _reset;

  @override
  void dispose() {
    _reset?.cancel();
    super.dispose();
  }

  Future<void> _copy() async {
    final view = View.maybeOf(context);
    final direction = Directionality.of(context);
    await Clipboard.setData(ClipboardData(text: widget.value));
    if (!mounted) return;
    HapticFeedback.selectionClick();
    setState(() => _copied = true);
    if (view != null) {
      unawaited(
        SemanticsService.sendAnnouncement(
          view,
          widget.copiedAnnouncement,
          direction,
        ),
      );
    }
    _reset?.cancel();
    _reset = Timer(const Duration(seconds: 2), () {
      if (mounted) setState(() => _copied = false);
    });
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final text = Theme.of(context).textTheme;
    final l = L.of(context);
    final spoken = widget.spellOut
        ? widget.value.replaceAll('-', '').split('').join(' ')
        : widget.value;

    return ConstrainedBox(
      constraints: const BoxConstraints(
        minHeight: AppSpace.minTapTarget + AppSpace.sm,
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: AppSpace.sm),
        child: Row(
          children: [
            ConstrainedBox(
              constraints: const BoxConstraints(minWidth: 40),
              child: Center(
                widthFactor: 1,
                child: Icon(
                  widget.icon,
                  size: AppIconSize.large,
                  color: c.textPrimary,
                ),
              ),
            ),
            const SizedBox(width: AppSpace.md),
            Expanded(
              child: Semantics(
                label: '${widget.caption}, $spoken',
                excludeSemantics: true,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Align(
                      alignment: AlignmentDirectional.centerStart,
                      child: Directionality(
                        textDirection: TextDirection.ltr,
                        child: Text(
                          widget.value,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: widget.useCodeStyle
                              ? AppTypography.code(
                                  color: c.textPrimary,
                                  size: AppTypography.body,
                                  weight: 600,
                                ).copyWith(letterSpacing: 0.8)
                              : text.titleSmall,
                        ),
                      ),
                    ),
                    Text(
                      widget.caption,
                      style: text.bodyMedium?.copyWith(color: c.textSecondary),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(width: AppSpace.sm),
            AppIconButton(
              icon: _copied ? Icons.check_rounded : Icons.copy_rounded,
              label: _copied ? l.actionCopied : widget.copyTooltip,
              tone: _copied ? c.success : c.textSecondary,
              onPressed: _copy,
            ),
          ],
        ),
      ),
    );
  }
}
