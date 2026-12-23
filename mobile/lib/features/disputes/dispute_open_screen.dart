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

import '../common/contact_support.dart';
import '../common/next_step.dart' show dealParcelName;
import '../deals/deal_parts.dart' show otherPerson;
import '../problems/problem_widgets.dart' show DeliveryHelpButton;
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
import '../../design/layout/app_scaffold.dart';
import '../../design/tokens.dart';
import '../../domain/deal.dart';
import '../../domain/dispute.dart';
import '../../l10n/app_localizations.dart';
import '../common/status_copy.dart';

class DisputeOpenScreen extends ConsumerStatefulWidget {
  const DisputeOpenScreen({required this.dealId, super.key});

  final int dealId;

  @override
  ConsumerState<DisputeOpenScreen> createState() => _DisputeOpenScreenState();
}

class _DisputeOpenScreenState extends ConsumerState<DisputeOpenScreen> {
  final _reason = TextEditingController();
  final _formKey = GlobalKey<FormState>();

  DisputeCategory? _category;
  bool _busy = false;
  bool _categoryTouched = false;

  @override
  void dispose() {
    _reason.dispose();
    super.dispose();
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
            // Re-deriving any of that here was wrong in both directions — a
            // *resolved* dispute passed the old `isActive` check, so the user
            // wrote a paragraph and only then learned it could not be filed,
            // and a client clock disagreed with the server about the deadline.
            if (!data.availableActions.contains('open_dispute')) {
              final existing = data.dispute;
              if (existing != null) {
                return SingleChildScrollView(
                  padding: AppScrollPadding.page(context),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      AppEmptyState(
                        title: disputeStatusCopy(
                          context,
                          existing.status,
                        ).label,
                        body: l.disputeExistingBody,
                        icon: Icons.gavel_rounded,
                      ),
                      const SizedBox(height: AppSpace.lg),
                      AppButton(
                        label: l.disputeViewAction,
                        icon: Icons.gavel_rounded,
                        onPressed: () => context.openDispute(existing.id),
                      ),
                      const SizedBox(height: AppSpace.md),
                      InfoNotice(
                        message: l.disputeNotAllowedReportHint,
                        icon: Icons.info_outline_rounded,
                      ),
                      const SizedBox(height: AppSpace.md),
                      DeliveryHelpButton(
                        deal: data,
                        variant: AppButtonVariant.secondary,
                      ),
                      const SizedBox(height: AppSpace.sm),
                      ContactSupportButton(dealId: data.id),
                    ],
                  ),
                );
              }
              return SingleChildScrollView(
                padding: AppScrollPadding.page(context),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    AppEmptyState(
                      title: data.pickupConfirmedAt == null
                          ? l.disputeNotAvailableTitle
                          : l.disputeWindowClosedTitle,
                      body: data.pickupConfirmedAt == null
                          ? l.disputeNotAvailableBody
                          : l.disputeWindowClosedBody,
                      icon: data.pickupConfirmedAt == null
                          ? Icons.schedule_rounded
                          : Icons.lock_clock_rounded,
                    ),
                    const SizedBox(height: AppSpace.lg),
                    InfoNotice(
                      message: l.disputeNotAllowedReportHint,
                      icon: Icons.info_outline_rounded,
                    ),
                    const SizedBox(height: AppSpace.md),
                    DeliveryHelpButton(
                      deal: data,
                      variant: AppButtonVariant.secondary,
                    ),
                    const SizedBox(height: AppSpace.sm),
                    ContactSupportButton(dealId: data.id),
                  ],
                ),
              );
            }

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
                    for (final category in categories)
                      if (chosen == null || chosen == category) ...[
                        AppOptionCard(
                          title: disputeCategoryLabel(
                            context,
                            category,
                            viewerIsSender: isSender,
                          ),
                          icon: _categoryIcon(category),
                          selected: chosen == category,
                          onTap: () => setState(() => _category = category),
                        ),
                        const SizedBox(height: AppSpace.md),
                      ],
                    if (chosen == null) ...[
                      HintLine(text: l.disputeOpenWhy),
                    ] else ...[
                      Center(
                        child: AppButton(
                          label: l.disputeChooseAnother,
                          variant: AppButtonVariant.tertiary,
                          expand: false,
                          onPressed: () => setState(() => _category = null),
                        ),
                      ),
                      const SizedBox(height: AppSpace.sm),
                      AppTextField(
                        label: l.disputeDescription,
                        controller: _reason,
                        hint: l.disputeDescriptionHint,
                        isRequired: true,
                        maxLines: 6,
                        minLines: 3,
                        maxLength: 2000,
                        validator: validators.required,
                      ),
                    ],
                    const SizedBox(height: AppSpace.md),
                    // Said before it is sent: it is a real consequence for
                    // the other person, and no promise to this one.
                    HintLine(
                      text: isSender
                          ? l.disputePauses(
                              otherPerson(l, data, isSender: true),
                            )
                          : l.disputePausesYours,
                      icon: Icons.pause_circle_outline_rounded,
                    ),
                    const SizedBox(height: AppSpace.sm),
                    HintLine(
                      text: l.disputeChatReadNotice(
                        otherPerson(l, data, isSender: isSender),
                      ),
                      icon: Icons.visibility_outlined,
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
                    const SizedBox(height: AppSpace.md),
                    Text(
                      l.disputePossibleUntil(
                        LocaleFormats.dateTime(locale, endsAt),
                      ),
                      textAlign: TextAlign.center,
                      style: Theme.of(context).textTheme.bodyMedium?.copyWith(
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
