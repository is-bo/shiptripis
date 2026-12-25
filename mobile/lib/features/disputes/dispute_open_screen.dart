/// Open a dispute.
///
/// A dispute freezes the traveller's payout. That is the single most important
/// thing a person opening one should understand before they tap, so it is
/// stated on the screen rather than buried in terms — both because it is fair
/// to the traveller and because it stops the feature being used as a nudge.
///
/// The window is server-owned: from pickup confirmation until the protection
/// window closes. Both refusals carry their own code and their own next step,
/// and neither is a generic failure.
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/app_state.dart';
import '../../app/router.dart';
import '../../core/api/api_exception.dart';
import '../../core/format/locale_formats.dart';
import '../../core/session/session.dart';
import '../../data/repositories.dart';
import '../../design/components/feedback.dart';
import '../../design/components/forms.dart';
import '../../design/components/navigation.dart';
import '../../design/components/primitives.dart';
import '../../design/components/status.dart';
import '../../design/layout/app_scaffold.dart';
import '../../design/tokens.dart';
import '../../domain/deal.dart';
import '../../domain/dispute.dart';
import '../../l10n/app_localizations.dart';
import '../common/contact_support.dart';
import '../common/next_step.dart' show dealParcelName;
import '../common/status_copy.dart';
import '../deals/deal_parts.dart' show asSentence, otherPerson;
import '../problems/problem_widgets.dart' show DeliveryHelpButton;

class DisputeOpenScreen extends ConsumerStatefulWidget {
  const DisputeOpenScreen({required this.dealId, super.key});

  final int dealId;

  @override
  ConsumerState<DisputeOpenScreen> createState() => _DisputeOpenScreenState();
}

class _DisputeOpenScreenState extends ConsumerState<DisputeOpenScreen> {
  final _reason = TextEditingController();
  final _formKey = GlobalKey<FormState>();
  final _noteKey = GlobalKey();

  DisputeCategory? _category;
  bool _busy = false;
  bool _categoryTouched = false;

  @override
  void dispose() {
    _reason.dispose();
    super.dispose();
  }

  void _pickCategory(DisputeCategory category) {
    final wasEmpty = _category == null;
    setState(() => _category = category);
    if (!wasEmpty) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final ctx = _noteKey.currentContext;
      if (!mounted || ctx == null) return;
      Scrollable.ensureVisible(
        ctx,
        duration: AppMotion.respecting(context, AppMotion.fast),
        alignment: 0.2,
      );
    });
  }

  Future<void> _submit() async {
    if (_busy) return;
    setState(() => _categoryTouched = true);
    final formOk = _formKey.currentState?.validate() ?? false;
    if (!formOk || _category == null) return;

    setState(() => _busy = true);
    final l = L.of(context);

    try {
      final dispute = await ref
          .read(disputeRepositoryProvider)
          .open(
            dealId: widget.dealId,
            category: _category!,
            reasonText: _reason.text.trim(),
          );
      if (!mounted) return;
      refreshVolatileState(ref);
      AppSnack.success(context, l.disputeOpened);
      context
        ..pop()
        ..openDispute(dispute.id);
    } on ApiException catch (error) {
      if (!mounted) return;

      // An existing dispute is not a failure — the server hands the same row
      // back. Anything that carries a `dispute_id` is somewhere to go.
      final existingId = error.intExtra('dispute_id');
      if (existingId != null) {
        AppSnack.info(context, l.disputeExistingOpenedBody);
        context
          ..pop()
          ..openDispute(existingId);
        return;
      }

      AppSnack.failure(
        context,
        error,
        fallback: switch (error.code.raw) {
          'dispute_not_available' => l.disputeNotAvailableBody,
          'dispute_window_closed' => l.disputeWindowClosedBody,
          'dispute_already_resolved' => l.disputeAlreadyResolvedBody,
          _ => null,
        },
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = L.of(context);
    final locale = Localizations.localeOf(context);
    final validators = Validators.of(context);
    final accountId = ref.watch(accountProvider.select((a) => a?.id));
    final deal = ref.watch(dealDetailProvider(widget.dealId));
    final loaded = deal.value;
    final canOpen = loaded?.availableActions.contains('open_dispute') ?? false;
    final endsAt = loaded?.protectionEndsAt;

    return DismissKeyboardOnTap(
      child: AppScaffold(
        topBar: AppTopBar(
          title: l.disputeOpenTitle,
          subtitle: loaded == null || accountId == null
              ? null
              : l.disputeAbout(
                  dealParcelName(l, loaded),
                  otherPerson(l, loaded, isSender: loaded.isSender(accountId)),
                ),
          showBack: true,
        ),
        body: AsyncView<Deal>(
          value: deal,
          onRetry: () => ref.invalidate(dealDetailProvider(widget.dealId)),
          loading: () => const Padding(
            padding: EdgeInsets.all(AppSpace.gutter),
            child: SkeletonDetail(),
          ),
          data: (data) {
            final perspective = accountId == null
                ? null
                : data.moneyPerspectiveFor(accountId);
            if (perspective == null) {
              return const Padding(
                padding: EdgeInsets.all(AppSpace.gutter),
                child: SkeletonDetail(),
              );
            }
            final isSender = perspective.isSender;
            // The server decides whether a new dispute may be opened: it owns
            // the party check, the window and the prior-dispute rule together.
            if (!data.availableActions.contains('open_dispute')) {
              return _NotPossibleView(deal: data);
            }

            final other = otherPerson(l, data, isSender: isSender);
            final chosen = _category;
            final categories = isSender
                ? DisputeCategory.senderSelectable
                : DisputeCategory.travelerSelectable;

            return Form(
              key: _formKey,
              child: SingleChildScrollView(
                padding: AppScrollPadding.pageWithFooter(
                  context,
                  top: AppSpace.xs,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (chosen == null && _categoryTouched) ...[
                      Semantics(
                        liveRegion: true,
                        child: HintLine(
                          text: l.validationSelectOne,
                          icon: Icons.error_outline_rounded,
                          color: context.colors.danger,
                        ),
                      ),
                      const SizedBox(height: AppSpace.md),
                    ],
                    AppRowCard(
                      children: [
                        for (final category in categories)
                          _ReasonRow(
                            label: _reasonLabel(l, category, otherName: other),
                            icon: _categoryIcon(category),
                            selected: chosen == category,
                            onTap: () => _pickCategory(category),
                          ),
                      ],
                    ),
                    if (chosen != null) ...[
                      const SizedBox(height: AppSpace.md),
                      KeyedSubtree(
                        key: _noteKey,
                        child: AppTextField(
                          label: l.disputeDescription,
                          labelInside: true,
                          controller: _reason,
                          hint: l.disputeDescriptionHint,
                          isRequired: true,
                          starred: false,
                          maxLines: 6,
                          minLines: 3,
                          maxLength: 2000,
                          validator: validators.required,
                        ),
                      ),
                    ],
                    const SizedBox(height: AppSpace.md),
                    InfoNotice(
                      title: isSender
                          ? asSentence(l.disputeStopsMoneyTitle(other))
                          : l.disputePausesYours,
                      message: isSender
                          ? l.disputeOpenNoticeSender(other)
                          : l.disputeChatReadNotice(other),
                      tone: StatusTone.progress,
                      icon: Icons.pause_circle_outline_rounded,
                    ),
                  ],
                ),
              ),
            );
          },
        ),
        footer: canOpen
            ? Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  AppButton(
                    label: l.disputeSubmit,
                    isLoading: _busy,
                    onPressed: _submit,
                  ),
                  // Shown, never used to decide: the server owns the window.
                  if (endsAt != null) ...[
                    const SizedBox(height: AppSpace.sm),
                    Text(
                      l.disputePossibleUntil(
                        LocaleFormats.dateTime(locale, endsAt),
                      ),
                      textAlign: TextAlign.center,
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: context.colors.textSecondary,
                      ),
                    ),
                  ],
                ],
              )
            : null,
      ),
    );
  }
}

class _NotPossibleView extends StatelessWidget {
  const _NotPossibleView({required this.deal});

  final Deal deal;

  @override
  Widget build(BuildContext context) {
    final l = L.of(context);
    final existing = deal.dispute;
    final hasExisting = existing != null;
    return SingleChildScrollView(
      padding: AppScrollPadding.page(context, top: AppSpace.xs),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          AppEmptyState(
            compact: true,
            title: hasExisting
                ? disputeStatusCopy(context, existing.status).label
                : deal.pickupConfirmedAt == null
                ? l.disputeNotAvailableTitle
                : l.disputeWindowClosedTitle,
            body: hasExisting
                ? l.disputeExistingBody
                : deal.pickupConfirmedAt == null
                ? l.disputeNotAvailableBody
                : l.disputeWindowClosedBody,
            icon: hasExisting
                ? Icons.gavel_rounded
                : deal.pickupConfirmedAt == null
                ? Icons.schedule_rounded
                : Icons.lock_clock_rounded,
          ),
          if (hasExisting) ...[
            AppButton(
              label: l.disputeViewAction,
              icon: Icons.gavel_rounded,
              onPressed: () => context.openDispute(existing.id),
            ),
            const SizedBox(height: AppSpace.md),
          ],
          InfoNotice(
            message: l.disputeNotAllowedReportHint,
            icon: Icons.info_outline_rounded,
          ),
          const SizedBox(height: AppSpace.md),
          DeliveryHelpButton(deal: deal, variant: AppButtonVariant.secondary),
          const SizedBox(height: AppSpace.sm),
          ContactSupportButton(dealId: deal.id),
        ],
      ),
    );
  }
}

class _ReasonRow extends StatelessWidget {
  const _ReasonRow({
    required this.label,
    required this.icon,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final IconData icon;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Semantics(
      button: true,
      inMutuallyExclusiveGroup: true,
      checked: selected,
      label: label,
      onTap: onTap,
      child: ExcludeSemantics(
        child: InkWell(
          onTap: onTap,
          borderRadius: AppRadius.rSm,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 52),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: AppSpace.sm),
              child: Row(
                children: [
                  Icon(icon, size: AppIconSize.large, color: c.textPrimary),
                  const SizedBox(width: AppSpace.md),
                  Expanded(
                    child: Text(
                      label,
                      style: Theme.of(context).textTheme.bodyLarge?.copyWith(
                        fontWeight: selected ? FontWeight.w600 : null,
                      ),
                    ),
                  ),
                  const SizedBox(width: AppSpace.sm),
                  Icon(
                    selected
                        ? Icons.radio_button_checked_rounded
                        : Icons.radio_button_unchecked_rounded,
                    size: AppIconSize.large,
                    color: selected ? c.brandInk : c.hairlineStrong,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

String _reasonLabel(
  L l,
  DisputeCategory category, {
  required String otherName,
}) => switch (category) {
  DisputeCategory.notDelivered => l.disputeReasonNotDelivered,
  DisputeCategory.damaged => l.disputeReasonDamaged,
  DisputeCategory.wrongItem => l.disputeReasonWrongItem,
  DisputeCategory.late => l.disputeReasonLate,
  DisputeCategory.notAsDescribed => l.disputeCategoryNotAsDescribed,
  DisputeCategory.noShow => asSentence(l.disputeReasonNoShow(otherName)),
  DisputeCategory.payment => l.disputeReasonPayment,
  DisputeCategory.other => l.disputeCategoryOther,
  DisputeCategory.unknown => l.stateUnexpectedTitle,
};

IconData _categoryIcon(DisputeCategory category) => switch (category) {
  DisputeCategory.notDelivered => Icons.search_off_rounded,
  DisputeCategory.damaged => Icons.broken_image_outlined,
  DisputeCategory.wrongItem ||
  DisputeCategory.notAsDescribed => Icons.compare_arrows_rounded,
  DisputeCategory.late => Icons.schedule_rounded,
  DisputeCategory.noShow => Icons.person_off_outlined,
  DisputeCategory.payment => Icons.payments_outlined,
  DisputeCategory.other || DisputeCategory.unknown => Icons.more_horiz_rounded,
};
