/// Payout detail screen.
///
/// Renders an authoritative view of a single payout from `GET /api/payouts/<ref>`.
/// Displays canonical EUR amount, snapshotted DZD conversion if applicable,
/// authoritative display state pill, rail, timestamps, and safe blocking reasons.
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/app_state.dart';
import '../../app/router.dart';
import '../../core/api/api_exception.dart';
import '../../core/api/error_codes.dart';
import '../../core/session/session.dart';
import '../../data/repositories.dart';
import '../../core/format/locale_formats.dart';
import '../../core/money/money.dart';
import '../../design/components/feedback.dart';
import '../../design/components/money.dart';
import '../../design/components/navigation.dart';
import '../../design/components/primitives.dart';
import '../../design/components/tracking.dart';
import '../../design/components/status.dart';
import '../../design/layout/app_scaffold.dart';
import '../../design/tokens.dart';
import '../../domain/payout.dart';
import '../../l10n/app_localizations.dart';
import '../common/status_copy.dart';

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

  @override
  Widget build(BuildContext context) {
    final reference = widget.reference;
    final l = L.of(context);
    final locale = Localizations.localeOf(context);
    final text = Theme.of(context).textTheme;
    final c = context.colors;

    final payoutAsync = ref.watch(payoutDetailProvider(reference));

    return AppScaffold(
      topBar: AppTopBar(
        title: l.payoutDetailTitle,
        subtitle: reference,
        showBack: true,
      ),
      body: RefreshIndicator(
        onRefresh: () async => ref.invalidate(payoutDetailProvider(reference)),
        child: AsyncView<PayoutMobile>(
          value: payoutAsync,
          onRetry: () => ref.invalidate(payoutDetailProvider(reference)),
          loading: () => ListView(
            padding: AppScrollPadding.page(context),
            children: const [SkeletonCardList()],
          ),
          data: (payout) {
            final change = payout.destinationChange;
            final stateCopy =
                change?.confirmed == true &&
                    payout.displayState == PayoutDisplayState.needsAttention
                ? StatusCopy(
                    label: l.payoutDestinationUnderReview,
                    tone: StatusTone.waiting,
                    icon: Icons.schedule_rounded,
                  )
                : payoutDisplayStateCopy(context, payout.displayState);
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

            return ListView(
              padding: AppScrollPadding.page(context),
              children: [
                if (payout.trackingNumber != null) ...[
                  TrackingNumberView(number: payout.trackingNumber),
                  const SizedBox(height: AppSpace.lg),
                ],

                // Top Financial Overview Card
                AppCard(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Wrap(
                        alignment: WrapAlignment.spaceBetween,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        spacing: AppSpace.md,
                        runSpacing: AppSpace.sm,
                        children: [
                          Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                l.moneyYourEarnings,
                                style: text.bodySmall?.copyWith(
                                  color: c.textSecondary,
                                ),
                              ),
                              const SizedBox(height: AppSpace.xs),
                              MoneyText(
                                payout.canonicalEurAmount,
                                semanticPrefix: l.moneyYourEarnings,
                              ),
                            ],
                          ),
                          StatusPill(
                            label: stateCopy.label,
                            tone: stateCopy.tone,
                            icon: stateCopy.icon,
                          ),
                        ],
                      ),

                      // DZD conversion snapshot if applicable
                      if (isDzd) ...[
                        const SizedBox(height: AppSpace.md),
                        Divider(height: 1, color: c.hairline),
                        const SizedBox(height: AppSpace.md),
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              l.payoutDzdTitle,
                              style: text.bodySmall?.copyWith(
                                color: c.textSecondary,
                              ),
                            ),
                            const SizedBox(height: AppSpace.xs),
                            Wrap(
                              spacing: AppSpace.md,
                              runSpacing: AppSpace.xs,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              children: [
                                MoneyText(Money.minor(dzdAmount, 'DZD', 0)),
                                if (fxRate != null)
                                  Text(
                                    l.payoutRateLabel(
                                      dzdRateEquation(context, fxRate),
                                    ),
                                    style: text.bodySmall?.copyWith(
                                      color: c.textSecondary,
                                      fontFeatures: const [
                                        FontFeature.tabularFigures(),
                                      ],
                                    ),
                                  ),
                              ],
                            ),
                          ],
                        ),
                      ],
                    ],
                  ),
                ),
                const SizedBox(height: AppSpace.lg),

                if (change != null) ...[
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
                  const SizedBox(height: AppSpace.lg),
                ] else if (blockingText != null) ...[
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
                  const SizedBox(height: AppSpace.lg),
                ],

                if (change == null &&
                    (configureEur ||
                        resumeEur ||
                        setupEurManual ||
                        replaceEurManual ||
                        setupDzd ||
                        replaceDzd)) ...[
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
                  const SizedBox(height: AppSpace.lg),
                ],

                // Method / Rail Info
                AppCard(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      DetailRow(
                        label: l.payoutRailLabel,
                        value: Text(
                          payoutRailLabel(context, payout.rail),
                          style: text.bodyMedium?.copyWith(
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ),
                      const SizedBox(height: AppSpace.sm),
                      DetailRow(
                        label: l.payoutReferenceLabel,
                        value: Text(
                          payout.reference,
                          style: text.bodySmall?.copyWith(
                            color: c.textTertiary,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: AppSpace.lg),

                if (payout.eligibleAt != null ||
                    payout.sentAt != null ||
                    payout.paidAt != null ||
                    (payout.protectionEndsAt != null &&
                        payout.protectionActive))
                  AppCard(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          l.deliveriesFilterHistory,
                          style: text.titleSmall?.copyWith(
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        if (payout.eligibleAt != null) ...[
                          const SizedBox(height: AppSpace.md),
                          DetailRow(
                            label: l.payoutEligibleAtLabel,
                            value: Text(
                              LocaleFormats.dateTime(
                                locale,
                                payout.eligibleAt!,
                              ),
                              style: text.bodyMedium,
                            ),
                          ),
                        ],
                        if (payout.sentAt != null) ...[
                          const SizedBox(height: AppSpace.sm),
                          DetailRow(
                            label: l.payoutSentAtLabel,
                            value: Text(
                              LocaleFormats.dateTime(locale, payout.sentAt!),
                              style: text.bodyMedium,
                            ),
                          ),
                        ],
                        if (payout.paidAt != null) ...[
                          const SizedBox(height: AppSpace.sm),
                          DetailRow(
                            label: l.payoutPaidAtLabel,
                            value: Text(
                              LocaleFormats.dateTime(locale, payout.paidAt!),
                              style: text.bodyMedium,
                            ),
                          ),
                        ],
                        if (payout.protectionEndsAt != null &&
                            payout.protectionActive) ...[
                          const SizedBox(height: AppSpace.sm),
                          DetailRow(
                            label: l.payoutProtectionEndsAtLabel,
                            value: Text(
                              LocaleFormats.dateTime(
                                locale,
                                payout.protectionEndsAt!,
                              ),
                              style: text.bodyMedium,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                const SizedBox(height: AppSpace.xxl),

                if (payout.dealId > 0) ...[
                  AppButton(
                    label: l.payoutDeliveryLabel,
                    variant: AppButtonVariant.secondary,
                    icon: Icons.handshake_outlined,
                    onPressed: () => context.openDeal(payout.dealId),
                  ),
                  const SizedBox(height: AppSpace.md),
                ],
              ],
            );
          },
        ),
      ),
    );
  }
}
