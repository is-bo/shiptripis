/// Waiting, sender-confirmation and "Taken as different" record views for a
/// different parcel at pickup.
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/app_state.dart';
import '../../core/api/api_exception.dart';
import '../../core/api/error_codes.dart';
import '../../core/format/locale_formats.dart';
import '../../core/format/sentences.dart';
import '../../data/repositories.dart';
import '../../design/components/feedback.dart';
import '../../design/components/navigation.dart';
import '../../design/components/primitives.dart';
import '../../design/layout/app_scaffold.dart';
import '../../design/tokens.dart';
import '../../domain/deal.dart';
import '../../domain/handover.dart';
import '../../l10n/app_localizations.dart';
import '../common/formatters.dart';
import '../problems/problem_widgets.dart';
import 'deal_parts.dart';
import 'parcel_refusal.dart';
import 'pickup_difference_parts.dart';

// ---------------------------------------------------------------------------
// 1.4: Traveler waiting for sender
// ---------------------------------------------------------------------------

class TravelerWaitingDifference extends ConsumerStatefulWidget {
  const TravelerWaitingDifference({
    required this.deal,
    required this.difference,
    super.key,
  });

  final Deal deal;
  final PickupDifference difference;

  @override
  ConsumerState<TravelerWaitingDifference> createState() =>
      _TravelerWaitingDifferenceState();
}

class _TravelerWaitingDifferenceState
    extends ConsumerState<TravelerWaitingDifference>
    with WidgetsBindingObserver {
  bool _busy = false;
  bool _backgrounded = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    switch (state) {
      case AppLifecycleState.paused:
      case AppLifecycleState.hidden:
        _backgrounded = true;
      case AppLifecycleState.resumed:
        if (_backgrounded && mounted) {
          _backgrounded = false;
          ref.invalidate(dealDetailProvider(widget.deal.id));
        }
      case AppLifecycleState.inactive:
      case AppLifecycleState.detached:
        break;
    }
  }

  Future<void> _refuseInstead() async {
    if (_busy) return;
    final dealId = widget.deal.id;
    setState(() => _busy = true);
    try {
      final problems =
          ref.read(dealProblemsProvider(dealId)).value ??
          await ref.read(problemRepositoryProvider).forDeal(dealId);
      if (!mounted) return;
      if (problems.liveRefusal != null) {
        // A live refusal already exists: withdraw this waiting difference so
        // staff can review that refusal, then open the refusal outcome screen.
        await ref
            .read(handoverRepositoryProvider)
            .withdrawDifference(
              dealId: dealId,
              differenceId: widget.difference.id,
            );
        if (!mounted) return;
        refreshVolatileState(ref);
        await Navigator.of(context).push(
          MaterialPageRoute<void>(
            builder: (_) => ParcelRefusedScreen(dealId: dealId),
          ),
        );
        return;
      }
      await Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => RefuseParcelScreen(dealId: dealId),
        ),
      );
    } on ApiException catch (error) {
      if (!mounted) return;
      if (error.isStale) refreshVolatileState(ref);
      AppSnack.failure(context, error);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = L.of(context);
    final c = context.colors;
    final text = Theme.of(context).textTheme;
    final locale = Localizations.localeOf(context);
    final name = otherPerson(l, widget.deal, isSender: false);
    final createdAt = widget.difference.createdAt;
    final tag = createdAt == null
        ? l.confirmDifferenceYourPhoto
        : l.takeDifferentYourPhotoAt(LocaleFormats.time(locale, createdAt));

    return AppScaffold(
      topBar: AppTopBar(
        title: l.waitingForPerson(name),
        showBack: true,
        showTitle: false,
        actions: [DeliveryHelpLink(deal: widget.deal)],
      ),
      footer: AppButton(
        label: l.waitingRefuseInstead,
        variant: AppButtonVariant.destructive,
        isLoading: _busy,
        onPressed: _refuseInstead,
      ),
      body: RefreshIndicator(
        onRefresh: () => refreshDeal(ref, widget.deal.id),
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: AppScrollPadding.pageWithFooter(context, top: AppSpace.xxl),
          children: [
            Center(
              child: SizedBox(
                width: 180,
                height: 180,
                child: DifferencePhotoTile(
                  dealId: widget.deal.id,
                  difference: widget.difference,
                  pillLabel: tag,
                  showRetry: true,
                  openViewer: true,
                ),
              ),
            ),
            const SizedBox(height: AppSpace.xxl),
            Semantics(
              header: true,
              liveRegion: true,
              child: Text(
                l.waitingForPerson(name),
                textAlign: TextAlign.center,
                style: text.headlineLarge,
              ),
            ),
            const SizedBox(height: AppSpace.sm),
            Text(
              l.waitingForPersonBody(name),
              textAlign: TextAlign.center,
              style: text.bodyLarge?.copyWith(color: c.textSecondary),
            ),
            const SizedBox(height: AppSpace.xxl),
            AppCard(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(
                    Icons.lock_outline_rounded,
                    size: AppIconSize.medium,
                    color: c.info,
                  ),
                  const SizedBox(width: AppSpace.md),
                  Expanded(
                    child: Text(
                      l.waitingCodeLockedNote(name),
                      style: text.bodyMedium,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// 1.3: Sender confirms the different parcel
// ---------------------------------------------------------------------------

class SenderConfirmDifference extends ConsumerStatefulWidget {
  const SenderConfirmDifference({
    required this.deal,
    required this.difference,
    required this.onConfirmed,
    required this.onDeclined,
    super.key,
  });

  final Deal deal;
  final PickupDifference difference;
  final Future<void> Function() onConfirmed;
  final VoidCallback onDeclined;

  @override
  ConsumerState<SenderConfirmDifference> createState() =>
      _SenderConfirmDifferenceState();
}

class _SenderConfirmDifferenceState
    extends ConsumerState<SenderConfirmDifference> {
  final _newPhotoVisible = ValueNotifier<bool>(false);
  bool _busyYes = false;
  bool _busyNo = false;

  bool get _busy => _busyYes || _busyNo;

  @override
  void didUpdateWidget(SenderConfirmDifference old) {
    super.didUpdateWidget(old);
    if (old.difference.id != widget.difference.id) {
      _newPhotoVisible.value = false;
    }
  }

  @override
  void dispose() {
    _newPhotoVisible.dispose();
    super.dispose();
  }

  Future<void> _answer(bool confirm) async {
    if (_busy) return;
    if (confirm && !_newPhotoVisible.value) return;
    setState(() {
      if (confirm) {
        _busyYes = true;
      } else {
        _busyNo = true;
      }
    });
    try {
      await ref
          .read(handoverRepositoryProvider)
          .answerDifference(
            dealId: widget.deal.id,
            differenceId: widget.difference.id,
            confirm: confirm,
          );
      if (!mounted) return;
      if (confirm) {
        await widget.onConfirmed();
      } else {
        refreshVolatileState(ref);
        widget.onDeclined();
      }
    } on ApiException catch (error) {
      if (!mounted) return;
      if (error.code == ApiErrorCode.pickupDifferenceClosed) {
        refreshVolatileState(ref);
        AppSnack.info(context, L.of(context).confirmDifferenceClosedRefresh);
        return;
      }
      if (error.isStale) refreshVolatileState(ref);
      AppSnack.failure(context, error);
    } finally {
      if (mounted) {
        setState(() {
          _busyYes = false;
          _busyNo = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = L.of(context);
    final c = context.colors;
    final name = otherPerson(l, widget.deal, isSender: true);

    return AppScaffold(
      topBar: AppTopBar(
        title: l.confirmDifferenceTitle,
        subtitle: l.confirmDifferenceSubtitle(name),
        showBack: true,
        actions: [DeliveryHelpLink(deal: widget.deal)],
      ),
      footer: ValueListenableBuilder<bool>(
        valueListenable: _newPhotoVisible,
        builder: (context, photoReady, _) => Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (!photoReady) ...[
              Text(
                l.confirmDifferenceWaitPhoto,
                textAlign: TextAlign.center,
                style: Theme.of(
                  context,
                ).textTheme.bodySmall?.copyWith(color: c.textSecondary),
              ),
              const SizedBox(height: AppSpace.sm),
            ],
            AppButton(
              label: l.confirmDifferenceYes,
              isLoading: _busyYes,
              onPressed: photoReady && !_busy ? () => _answer(true) : null,
            ),
            const SizedBox(height: AppSpace.sm),
            AppButton(
              label: l.confirmDifferenceNo,
              variant: AppButtonVariant.destructive,
              isLoading: _busyNo,
              onPressed: !_busy ? () => _answer(false) : null,
            ),
          ],
        ),
      ),
      body: ListView(
        padding: AppScrollPadding.pageWithFooter(context, top: AppSpace.xs),
        children: [
          Row(
            children: [
              Expanded(
                child: PostedPhotoTile(
                  requestId: widget.deal.deliveryRequestId,
                  pillLabel: l.confirmDifferenceYourPhoto,
                  openViewer: true,
                ),
              ),
              const SizedBox(width: AppSpace.sm + 2),
              Expanded(
                child: DifferencePhotoTile(
                  dealId: widget.deal.id,
                  difference: widget.difference,
                  pillLabel: asSentence(l.collectPhotoFrom(name)),
                  showRetry: true,
                  openViewer: true,
                  onVisibleChanged: (visible) {
                    if (_newPhotoVisible.value != visible) {
                      _newPhotoVisible.value = visible;
                    }
                  },
                ),
              ),
            ],
          ),
          const SizedBox(height: AppSpace.md),
          DifferenceChangesCard(
            deal: widget.deal,
            difference: widget.difference,
          ),
          const SizedBox(height: AppSpace.md),
          HintLine(
            text: l.confirmDifferenceCounts(name),
            icon: Icons.shield_outlined,
            color: c.success,
          ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// 1.5: "Taken as different" (permanent record on delivery details)
// ---------------------------------------------------------------------------

class TakenAsDifferentScreen extends ConsumerWidget {
  const TakenAsDifferentScreen({required this.dealId, super.key});

  final int dealId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = L.of(context);
    final deal = ref.watch(dealDetailProvider(dealId)).value;
    final open = DealGate.canOpen(ref, deal);
    return AppScaffold(
      topBar: AppTopBar(
        title: l.takenAsDifferentTitle,
        showBack: true,
        actions: [if (open) DeliveryHelpLink(deal: deal!)],
      ),
      body: DealGate(
        dealId: dealId,
        builder: (context, deal, isSender) {
          final difference = deal.handover?.difference;
          if (difference == null) {
            return ListView(
              padding: AppScrollPadding.page(context),
              children: [
                AppEmptyState(
                  title: l.takenAsDifferentTitle,
                  body: l.photoNoLongerKept,
                  icon: Icons.photo_library_outlined,
                ),
              ],
            );
          }
          final locale = Localizations.localeOf(context);
          final c = context.colors;
          final other = otherPerson(l, deal, isSender: isSender);
          final afterWho = isSender ? other : l.takenAsDifferentYouShort;
          final afterLabel = difference.createdAt == null
              ? afterWho
              : l.takenAsDifferentAfter(
                  afterWho,
                  LocaleFormats.time(locale, difference.createdAt!),
                );
          final pickupAt =
              deal.handover?.pickupConfirmedAt ?? deal.pickupConfirmedAt;

          return ListView(
            padding: AppScrollPadding.page(context, top: AppSpace.xs),
            children: [
              Row(
                children: [
                  Expanded(
                    child: PostedPhotoTile(
                      requestId: deal.deliveryRequestId,
                      pillLabel: l.takenAsDifferentBefore,
                      showGoneIfMissing: true,
                      openViewer: true,
                    ),
                  ),
                  const SizedBox(width: AppSpace.sm + 2),
                  Expanded(
                    child: DifferencePhotoTile(
                      dealId: deal.id,
                      difference: difference,
                      pillLabel: afterLabel,
                      showRetry: true,
                      openViewer: true,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: AppSpace.lg),
              DifferenceChangesCard(deal: deal, difference: difference),
              const SizedBox(height: AppSpace.lg),
              AppCard(
                child: Column(
                  children: [
                    if (difference.createdAt != null)
                      _TimeRow(
                        icon: Icons.handshake_outlined,
                        label: isSender
                            ? personSentence(
                                l.takenAsDifferentTravelerAgreed(other),
                              )
                            : l.takenAsDifferentYouAgreed,
                        time: _formatMoment(locale, difference.createdAt!),
                      ),
                    if (difference.closedAt != null) ...[
                      if (difference.createdAt != null)
                        const SizedBox(height: AppSpace.md),
                      _TimeRow(
                        icon: Icons.verified_outlined,
                        label: isSender
                            ? l.takenAsDifferentYouConfirmed
                            : personSentence(
                                l.takenAsDifferentSenderConfirmed(other),
                              ),
                        time: _formatMoment(locale, difference.closedAt!),
                      ),
                    ],
                    if (pickupAt != null) ...[
                      if (difference.createdAt != null ||
                          difference.closedAt != null)
                        const SizedBox(height: AppSpace.md),
                      _TimeRow(
                        icon: Icons.vpn_key_outlined,
                        label: l.takenAsDifferentPickupEntered,
                        time: _formatMoment(locale, pickupAt),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(height: AppSpace.lg),
              HintLine(
                text: l.takenAsDifferentStaffNote,
                icon: Icons.shield_outlined,
                color: c.textSecondary,
              ),
            ],
          );
        },
      ),
    );
  }

  static String _formatMoment(Locale locale, DateTime when) =>
      DateUtils.isSameDay(when.toLocal(), DateTime.now())
      ? LocaleFormats.time(locale, when)
      : LocaleFormats.dateTime(locale, when);
}

class _TimeRow extends StatelessWidget {
  const _TimeRow({required this.icon, required this.label, required this.time});

  final IconData icon;
  final String label;
  final String time;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final text = Theme.of(context).textTheme;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, size: AppIconSize.medium, color: c.success),
        const SizedBox(width: AppSpace.md),
        // From the next day on the time carries its date: it drops below the
        // label when the two do not fit on one line.
        Expanded(
          child: Wrap(
            alignment: WrapAlignment.spaceBetween,
            spacing: AppSpace.sm,
            children: [
              Text(label, style: text.bodyMedium),
              Text(
                time,
                style: text.bodySmall?.copyWith(color: c.textSecondary),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// 1.6: "You can't take this one"
// ---------------------------------------------------------------------------

class CannotTakeParcelScreen extends ConsumerWidget {
  const CannotTakeParcelScreen({
    required this.dealId,
    required this.reason,
    this.maxWeightKg,
    super.key,
  });

  final int dealId;
  final String reason;
  final String? maxWeightKg;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = L.of(context);
    final c = context.colors;
    final text = Theme.of(context).textTheme;
    final deal = ref.watch(dealDetailProvider(dealId)).value;
    final name = deal == null
        ? l.dealTheSender
        : otherPerson(l, deal, isSender: false);

    final parsedMax = maxWeightKg == null
        ? null
        : double.tryParse(maxWeightKg!);
    final subtitle = switch (reason) {
      'needs_approval' => l.cannotTakeNeedsApproval(name),
      'category_unavailable' => l.cannotTakeUnavailable(name),
      'too_heavy' =>
        parsedMax != null
            ? l.cannotTakeTooHeavy(formatWeight(context, parsedMax), name)
            : l.cannotTakeTooHeavyGeneric(name),
      _ => l.cannotTakeUnavailable(name),
    };

    return AppScaffold(
      topBar: AppTopBar(
        title: l.cannotTakeTitle,
        showBack: true,
        showTitle: false,
        actions: [if (deal != null) DeliveryHelpLink(deal: deal)],
      ),
      footer: AppButton(
        label: l.cannotTakeRefuseAction,
        onPressed: () => Navigator.of(context).pushReplacement(
          MaterialPageRoute<void>(
            builder: (_) => RefuseParcelScreen(dealId: dealId),
          ),
        ),
      ),
      body: ListView(
        padding: AppScrollPadding.pageWithFooter(context, top: AppSpace.xxl),
        children: [
          Center(
            child: Container(
              width: 88,
              height: 88,
              decoration: BoxDecoration(
                color: c.dangerSoft,
                shape: BoxShape.circle,
              ),
              child: Icon(Icons.block_rounded, color: c.danger, size: 44),
            ),
          ),
          const SizedBox(height: AppSpace.xxl),
          Semantics(
            header: true,
            child: Text(
              l.cannotTakeTitle,
              textAlign: TextAlign.center,
              style: text.headlineLarge,
            ),
          ),
          const SizedBox(height: AppSpace.sm),
          Text(
            subtitle,
            textAlign: TextAlign.center,
            style: text.bodyLarge?.copyWith(color: c.textSecondary),
          ),
          const SizedBox(height: AppSpace.xxl),
          AppCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(l.cannotTakeListTitle, style: text.titleSmall),
                const SizedBox(height: AppSpace.md),
                _RuleLine(
                  icon: Icons.dangerous_outlined,
                  label: l.cannotTakeRuleForbidden,
                ),
                const SizedBox(height: AppSpace.md),
                _RuleLine(
                  icon: Icons.assignment_late_outlined,
                  label: l.cannotTakeRuleApproval,
                ),
                const SizedBox(height: AppSpace.md),
                _RuleLine(
                  icon: Icons.scale_outlined,
                  label: l.cannotTakeRuleWeight,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _RuleLine extends StatelessWidget {
  const _RuleLine({required this.icon, required this.label});

  final IconData icon;
  final String label;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, size: AppIconSize.medium, color: c.attention),
        const SizedBox(width: AppSpace.md),
        Expanded(
          child: Text(label, style: Theme.of(context).textTheme.bodyMedium),
        ),
      ],
    );
  }
}
