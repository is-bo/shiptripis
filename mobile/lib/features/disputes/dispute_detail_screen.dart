/// One dispute.
///
/// Three things this screen is careful about:
///
/// * **The settlement is the platform's arithmetic, not the client's.** When a
///   dispute resolves, the server publishes only this viewer's figures. They
///   are rendered. Nothing here splits, subtracts or reconciles them —
///   `Money` has no operators, which makes that structural rather than a
///   convention.
///
/// * **Evidence links are fetched at the moment of viewing.** A signed URL
///   expires in about five minutes, so caching one produces a dead link later.
///   The URL is never stored, never logged and never put in a route.
///
/// * **The timeline reads from event kinds and allowlisted payload keys**, not
///   from prose. Staff notes are filtered out server-side for a party, and this
///   screen never tries to reconstruct them.
library;

import 'dart:io';
import 'dart:ui' show PathMetric;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart' show ImageSource, XFile;
import 'package:url_launcher/url_launcher.dart';

import '../../app/app_state.dart';
import '../../app/router.dart';
import '../../core/api/api_exception.dart';
import '../../core/format/locale_formats.dart';
import '../../core/live/live_updates.dart';
import '../../core/media/pick_blocked_message.dart';
import '../../core/media/pick_guard.dart';
import '../../core/money/local_prices.dart';
import '../../core/session/session.dart';
import '../../data/repositories.dart';
import '../../design/components/feedback.dart';
import '../../design/components/forms.dart';
import '../../design/components/images.dart';
import '../../design/components/money.dart';
import '../../design/components/navigation.dart';
import '../../design/components/primitives.dart';
import '../../design/components/sheets.dart';
import '../../design/components/status.dart';
import '../../design/components/tracking.dart';
import '../../design/components/trip.dart';
import '../../design/layout/app_scaffold.dart';
import '../../design/tokens.dart';
import '../../domain/deal.dart';
import '../../domain/dispute.dart';
import '../../domain/money_perspective.dart';
import '../../l10n/app_localizations.dart';
import '../common/next_step.dart' show dealParcelName;
import '../common/status_copy.dart';
import '../deals/deal_parts.dart' show ParcelRow, otherPerson;
import '../support/support_widgets.dart';

/// What the seeded policy accepts today. Local checks only save a doomed
/// upload; the server decides.
const _maxEvidenceBytes = 25 * 1024 * 1024;
const _maxEvidenceItems = 20;

final _disputeQuery = FutureProvider.autoDispose
    .family<Dispute, ({int? accountId, int disputeId})>((ref, key) async {
      final unsubscribe = ref
          .read(liveUpdatesProvider)
          .register(LiveResource.dispute(key.disputeId), ref.invalidateSelf);
      ref.onDispose(unsubscribe);
      final repo = ref.watch(disputeRepositoryProvider);
      final result = await repo.byId(
        key.disputeId,
        cancelToken: cancelOnDispose(ref),
      );
      if (ref.read(accountProvider)?.id != key.accountId) {
        throw StateError('Discarded a dispute read from an older session.');
      }
      return result;
    });
final _disputeProvider = Provider.autoDispose.family<AsyncValue<Dispute>, int>((
  ref,
  disputeId,
) {
  final accountId = ref.watch(accountProvider.select((account) => account?.id));
  final query = _disputeQuery((accountId: accountId, disputeId: disputeId));
  // ignore: experimental_member_use
  ref.onManualInvalidation(() => ref.invalidate(query));
  return ref.watch(query);
});

/// The signed address of one photo, for as long as its tile is on screen: it
/// expires in minutes, so nothing keeps it longer.
final _evidencePhotoProvider = FutureProvider.autoDispose
    .family<String, ({int disputeId, int evidenceId})>((ref, key) async {
      ref.watch(accountSessionProvider);
      final link = await ref
          .watch(disputeRepositoryProvider)
          .evidenceUrl(disputeId: key.disputeId, evidenceId: key.evidenceId);
      return link.url;
    });

class DisputeDetailScreen extends ConsumerStatefulWidget {
  const DisputeDetailScreen({required this.disputeId, super.key});

  final int disputeId;

  @override
  ConsumerState<DisputeDetailScreen> createState() =>
      _DisputeDetailScreenState();
}

class _DisputeDetailScreenState extends ConsumerState<DisputeDetailScreen> {
  bool _busy = false;
  double _progress = 0;

  void _refresh() => ref.invalidate(_disputeProvider(widget.disputeId));

  Future<void> _addNote() async {
    final text = await showAppSheet<String>(
      context,
      builder: (sheetContext) => const _NoteSheet(),
    );
    if (text == null || text.isEmpty || !mounted) return;

    setState(() => _busy = true);
    try {
      await ref
          .read(disputeRepositoryProvider)
          .addText(disputeId: widget.disputeId, text: text);
      if (!mounted) return;
      _refresh();
      AppSnack.success(context, L.of(context).disputeEvidenceAdded);
    } on ApiException catch (error) {
      if (!mounted) return;
      _explain(error);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _addPhoto() async {
    final l = L.of(context);
    final guard = ref.read(pickGuardProvider);
    final XFile? picked;
    try {
      picked = await guard.pickImage(
        PickPurpose.disputeEvidence,
        source: ImageSource.gallery,
        imageQuality: 92,
      );
    } on PickBlockedException catch (error) {
      if (mounted) {
        AppSnack.failure(context, null, fallback: l.pickBlocked(error));
      }
      return;
    }
    if (picked == null || !mounted) return;

    final bytes = await File(picked.path).length();
    if (!mounted) return;
    if (bytes > _maxEvidenceBytes) {
      AppSnack.info(context, l.disputeFileTooLarge('25 MB'));
      return;
    }

    setState(() {
      _busy = true;
      _progress = 0;
    });
    try {
      await ref
          .read(disputeRepositoryProvider)
          .addPhoto(
            disputeId: widget.disputeId,
            filePath: picked.path,
            fileName: picked.name,
            onProgress: (sent, total) {
              if (mounted && total > 0) {
                setState(() => _progress = sent / total);
              }
            },
          );
      if (!mounted) return;
      _refresh();
      AppSnack.success(context, l.disputeEvidenceAdded);
    } on ApiException catch (error) {
      if (!mounted) return;
      _explain(error);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _explain(ApiException error) {
    final l = L.of(context);
    final message = switch (error.code.raw) {
      'dispute_evidence_limit_reached' => l.disputeEvidenceLimitReached,
      'dispute_evidence_too_large' => l.disputeFileTooLarge(
        _formatBytes(error.intExtra('max_evidence_bytes')),
      ),
      'dispute_evidence_type_not_allowed' => l.disputeFileTypeNotAllowed,
      'dispute_evidence_type_mismatch' => l.disputeEvidenceTypeMismatchBody,
      'dispute_evidence_content_mismatch' =>
        l.disputeEvidenceContentMismatchBody,
      'dispute_not_active' => l.disputeEvidenceClosedBody,
      'dispute_evidence_text_required' => l.disputeEvidenceTextRequiredBody,
      'dispute_evidence_file_required' => l.disputeEvidenceFileRequiredBody,
      _ => null,
    };
    AppSnack.failure(context, error, fallback: message);
  }

  static String _formatBytes(int? bytes) =>
      bytes == null ? '25 MB' : '${(bytes / (1024 * 1024)).round()} MB';

  /// Fetches a fresh signed URL and opens it. Never cached — it expires in
  /// minutes and a stored one is a broken link waiting to happen.
  Future<void> _view(DisputeEvidence evidence) async {
    final l = L.of(context);
    try {
      final link = await ref
          .read(disputeRepositoryProvider)
          .evidenceUrl(disputeId: widget.disputeId, evidenceId: evidence.id);
      final uri = Uri.tryParse(link.url);
      if (!mounted) return;
      if (uri == null ||
          !await launchUrl(uri, mode: LaunchMode.externalApplication)) {
        if (!mounted) return;
        AppSnack.info(context, l.disputeEvidenceOpenFailed);
      }
    } on ApiException catch (error) {
      if (!mounted) return;
      AppSnack.failure(context, error);
    }
  }

  void _openDetails({
    required Dispute dispute,
    required Deal? deal,
    required bool? viewerIsSender,
    required bool isSender,
    required String evidenceTitle,
    required String otherName,
  }) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => LocalMoney.paid(
          rate: isSender ? deal?.paidRate : null,
          child: _DisputeDetailsPage(
            dispute: dispute,
            deal: deal,
            viewerIsSender: viewerIsSender,
            isSender: isSender,
            evidenceTitle: evidenceTitle,
            otherName: otherName,
            onView: _view,
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l = L.of(context);
    final accountId = ref.watch(
      accountProvider.select((account) => account?.id),
    );
    final dispute = ref.watch(_disputeProvider(widget.disputeId));
    final loaded = dispute.value;
    final deal = loaded == null
        ? null
        : ref.watch(dealDetailProvider(loaded.dealId)).value;

    final viewerIsSender = loaded == null
        ? null
        : _viewerIsSender(loaded, accountId, deal);
    final isSender = viewerIsSender ?? (loaded?.travelerPayout == null);
    final other = deal == null
        ? (isSender ? l.dealTheTraveler : l.dealTheSender)
        : otherPerson(l, deal, isSender: isSender);

    final collecting = loaded?.canAddEvidence ?? false;
    final decided = loaded != null && !loaded.isActive && loaded.hasResolution;
    final canAddPhoto =
        collecting && loaded!.evidence.length < _maxEvidenceItems;

    final topBar = loaded == null
        ? AppTopBar(title: l.disputeDetailTitle, showBack: true)
        : AppTopBar(
            title: _screenTitle(
              l,
              loaded,
              isSender: isSender,
              otherName: other,
            ),
            subtitle: _screenSubtitle(
              context,
              l,
              loaded,
              deal: deal,
              viewerIsSender: viewerIsSender,
              isSender: isSender,
              otherName: other,
              decided: decided,
            ),
            showBack: true,
          );

    final Widget? footer = canAddPhoto
        ? AppButton(
            label: l.disputeAddPhoto,
            icon: Icons.photo_camera_outlined,
            isLoading: _busy,
            onPressed: _addPhoto,
          )
        : (decided || (loaded != null && !loaded.isActive))
        ? AppButton(
            label: l.disputeSeeDelivery,
            onPressed: () => context.openDeal(loaded.dealId),
          )
        : null;

    return AppScaffold(
      topBar: topBar,
      footer: footer,
      body: RefreshIndicator(
        onRefresh: () async => _refresh(),
        child: AsyncView<Dispute>(
          value: dispute,
          onRetry: _refresh,
          loading: () => ListView(
            padding: AppScrollPadding.page(context),
            children: const [SkeletonDetail()],
          ),
          data: (data) {
            final evidenceTitle = _evidenceHeading(l, data, accountId);
            final caseRef = _caseReference(data);
            void openDetails() => _openDetails(
              dispute: data,
              deal: deal,
              viewerIsSender: viewerIsSender,
              isSender: isSender,
              evidenceTitle: evidenceTitle,
              otherName: other,
            );

            final rail = AppCard(
              child: _DisputeRail(
                dispute: data,
                accountId: accountId,
                otherName: other,
              ),
            );

            return LocalMoney.paid(
              rate: isSender ? deal?.paidRate : null,
              child: Builder(
                builder: (context) => SingleChildScrollView(
                  physics: const AlwaysScrollableScrollPhysics(),
                  padding: footer != null
                      ? AppScrollPadding.pageWithFooter(
                          context,
                          top: AppSpace.xs,
                        )
                      : AppScrollPadding.page(context, top: AppSpace.xs),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      rail,
                      if (data.isActive) ...[
                        if (data.payoutFrozen) ...[
                          const SizedBox(height: AppSpace.md),
                          _ActiveHoldNotice(dispute: data, isSender: isSender),
                        ] else if (data.payoutAlreadySettled) ...[
                          const SizedBox(height: AppSpace.md),
                          InfoNotice(message: l.disputePayoutSettledBody),
                        ],
                        if (data.status == DisputeStatus.awaitingEvidence) ...[
                          const SizedBox(height: AppSpace.md),
                          InfoNotice(
                            message: l.disputeNextAwaitingEvidence,
                            tone: StatusTone.action,
                            icon: Icons.attach_file_rounded,
                          ),
                        ],
                        const SizedBox(height: AppSpace.lg),
                        _SectionLabel(title: evidenceTitle),
                        const SizedBox(height: AppSpace.sm),
                        _Evidence(
                          dispute: data,
                          busy: _busy,
                          progress: _progress,
                          editable: collecting,
                          onAddNote: _addNote,
                          onAddPhoto: _addPhoto,
                          onView: _view,
                        ),
                        const SizedBox(height: AppSpace.lg),
                        AppRowCard(
                          children: [
                            AppRow(
                              leading: const SupportAvatar(size: 40),
                              title: l.supportWriteTitle,
                              subtitle: l.supportOnlyWeRead(other),
                              onTap: () =>
                                  context.openSupport(dealId: data.dealId),
                            ),
                            AppRow(
                              icon: Icons.receipt_long_outlined,
                              title: l.requestDetails,
                              subtitle: l.disputeDetailsRowSubtitle(caseRef),
                              onTap: openDetails,
                            ),
                          ],
                        ),
                      ] else ...[
                        if (data.payoutAlreadySettled) ...[
                          const SizedBox(height: AppSpace.md),
                          InfoNotice(message: l.disputePayoutSettledBody),
                        ],
                        if (decided)
                          _DecisionBody(
                            dispute: data,
                            deal: deal,
                            isSender: isSender,
                            caseRef: caseRef,
                            onOpenDetails: openDetails,
                          )
                        else ...[
                          const SizedBox(height: AppSpace.lg),
                          AppRowCard(
                            children: [
                              AppRow(
                                leading: const SupportAvatar(size: 40),
                                title: l.supportWriteTitle,
                                subtitle: l.supportOnlyWeRead(other),
                                onTap: () =>
                                    context.openSupport(dealId: data.dealId),
                              ),
                              AppRow(
                                icon: Icons.receipt_long_outlined,
                                title: l.requestDetails,
                                subtitle: l.disputeDetailsDecidedRowSubtitle(
                                  caseRef,
                                ),
                                onTap: openDetails,
                              ),
                            ],
                          ),
                        ],
                      ],
                    ],
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}

/// A party's dispute is visible to both sides; the deal tells the role when
/// loaded, otherwise the opener's role and user do.
bool? _viewerIsSender(Dispute dispute, int? accountId, Deal? deal) {
  if (accountId != null && deal != null) return deal.isSender(accountId);
  if (accountId == null || dispute.openedById == null) return null;
  return switch (dispute.openedByRole) {
    'sender' => accountId == dispute.openedById,
    'traveler' => accountId != dispute.openedById,
    _ => null,
  };
}

String _caseReference(Dispute dispute) {
  final ref = (dispute.publicReference ?? '').trim();
  return ref.isNotEmpty ? ref : '#${dispute.id}';
}

String _evidenceHeading(L l, Dispute dispute, int? accountId) {
  if (accountId == null || dispute.evidence.isEmpty) {
    return dispute.evidence.isEmpty
        ? l.disputeWhatYouSent
        : l.disputeEvidenceTitle;
  }
  final hasUnknown = dispute.evidence.any((e) => e.submittedById == null);
  if (hasUnknown) return l.disputeEvidenceTitle;
  final hasOther = dispute.evidence.any((e) => e.submittedById != accountId);
  return hasOther ? l.disputeWhatBothSent : l.disputeWhatYouSent;
}

String _screenTitle(
  L l,
  Dispute dispute, {
  required bool isSender,
  required String otherName,
}) {
  if (dispute.isActive) {
    return dispute.status == DisputeStatus.awaitingEvidence
        ? l.disputeWaitingProofTitle
        : l.disputeCheckingTitle;
  }
  if (!dispute.hasResolution) {
    return dispute.status == DisputeStatus.closed
        ? l.disputeStatusClosed
        : l.disputeDetailTitle;
  }
  return switch (dispute.resolution) {
    DisputeResolution.fullSenderRefund =>
      isSender
          ? l.disputeDecidedRefundSenderTitle
          : l.disputeDecidedRefundTravelerTitle,
    DisputeResolution.fullTravelerPayout =>
      isSender
          ? l.disputeDecidedTravelerPaidSenderTitle(otherName)
          : l.disputeDecidedTravelerPaidTravelerTitle,
    DisputeResolution.partialSplit =>
      isSender
          ? l.disputeDecidedSplitSenderTitle
          : l.disputeDecidedSplitTravelerTitle,
    DisputeResolution.unknown => l.disputeDetailTitle,
  };
}

String _screenSubtitle(
  BuildContext context,
  L l,
  Dispute dispute, {
  required Deal? deal,
  required bool? viewerIsSender,
  required bool isSender,
  required String otherName,
  required bool decided,
}) {
  final category = disputeCategoryLabel(
    context,
    dispute.category,
    viewerIsSender: viewerIsSender ?? isSender,
  );
  if (deal == null) return category;
  final parcel = dealParcelName(l, deal);
  final about = decided && !isSender
      ? l.disputeFromName(parcel, otherName)
      : l.disputeAbout(parcel, otherName);
  return decided ? about : '$category · $about';
}

class _DisputeRail extends StatelessWidget {
  const _DisputeRail({
    required this.dispute,
    required this.accountId,
    required this.otherName,
  });

  final Dispute dispute;
  final int? accountId;
  final String otherName;

  @override
  Widget build(BuildContext context) {
    final l = L.of(context);
    final firstLabel = accountId != null && dispute.openedById != null
        ? (dispute.openedById == accountId
              ? l.disputeStageYouTold
              : l.disputeStageOtherTold(otherName))
        : l.disputeStageOpened;
    final done = dispute.isActive
        ? 1
        : dispute.status == DisputeStatus.unknown
        ? 1
        : 3;
    return StepRail(
      done: done,
      moving: dispute.isActive,
      steps: [
        RailStep(label: firstLabel),
        RailStep(
          label: l.disputeStageWeCheck,
          activeIcon: dispute.status == DisputeStatus.awaitingEvidence
              ? Icons.add_photo_alternate_outlined
              : Icons.search_rounded,
        ),
        RailStep(
          label: l.disputeStageWeDecide,
          activeIcon: Icons.gavel_rounded,
        ),
      ],
    );
  }
}

class _ActiveHoldNotice extends StatelessWidget {
  const _ActiveHoldNotice({required this.dispute, required this.isSender});

  final Dispute dispute;
  final bool isSender;

  @override
  Widget build(BuildContext context) {
    final l = L.of(context);
    if (isSender && dispute.collectedTotal != null) {
      return InfoNotice(
        title: l.disputeStaysWithUs(
          dispute.collectedTotal!.textFor(context, MoneySide.pays),
        ),
        message: l.disputeStaysWithUsBody,
        tone: StatusTone.progress,
        icon: Icons.pause_circle_outline_rounded,
      );
    }
    return InfoNotice(
      title: isSender
          ? l.disputePayoutFrozenTitle
          : l.disputePayoutFrozenTravelerTitle,
      message: l.disputeFreezesPayoutBody,
      tone: StatusTone.progress,
      icon: Icons.pause_circle_outline_rounded,
    );
  }
}

class _DecisionBody extends StatelessWidget {
  const _DecisionBody({
    required this.dispute,
    required this.deal,
    required this.isSender,
    required this.caseRef,
    required this.onOpenDetails,
  });

  final Dispute dispute;
  final Deal? deal;
  final bool isSender;
  final String caseRef;
  final VoidCallback onOpenDetails;

  @override
  Widget build(BuildContext context) {
    final l = L.of(context);
    final c = context.colors;
    final text = Theme.of(context).textTheme;
    final note = (dispute.resolutionNote ?? '').trim();

    final senderAmount = isSender ? dispute.senderRefund : null;
    final travelerAmount = !isSender ? dispute.travelerPayout : null;
    final originalPay = !isSender
        ? deal?.terms?.totalFor(MoneyPerspective.traveler)
        : null;
    final showInsteadOf =
        originalPay != null &&
        originalPay.isPositive &&
        travelerAmount != null &&
        originalPay != travelerAmount &&
        (dispute.resolution == DisputeResolution.partialSplit ||
            dispute.resolution == DisputeResolution.fullSenderRefund);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (senderAmount != null) ...[
          const SizedBox(height: AppSpace.md),
          MoneyHero(
            amount: senderAmount,
            label: l.moneyRefundToYou,
            side: MoneySide.pays,
            caption: dispute.collectedTotal == null
                ? null
                : l.disputeOfYouPaid(
                    dispute.collectedTotal!.textFor(context, MoneySide.pays),
                  ),
          ),
        ] else if (travelerAmount != null) ...[
          const SizedBox(height: AppSpace.md),
          MoneyHero(
            amount: travelerAmount,
            label: l.moneyYouReceive,
            side: MoneySide.earns,
            caption: showInsteadOf
                ? l.disputeInsteadOf(
                    originalPay.textFor(context, MoneySide.earns),
                  )
                : null,
          ),
        ],
        if (note.isNotEmpty) ...[
          const SizedBox(height: AppSpace.md),
          AppCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  l.disputeWhyLabel,
                  style: text.labelMedium?.copyWith(color: c.textSecondary),
                ),
                const SizedBox(height: AppSpace.xs),
                Text(l.scheduleQuote(note), style: text.bodyLarge),
              ],
            ),
          ),
        ],
        const SizedBox(height: AppSpace.md),
        AppRowCard(
          children: [
            if (isSender && senderAmount != null)
              AppRow(
                icon: senderAmount.isPositive
                    ? Icons.credit_card_rounded
                    : Icons.info_outline_rounded,
                title: senderAmount.isPositive
                    ? l.disputeBackHowPaidTitle
                    : l.disputeNoRefundSentTitle,
                subtitle: l.disputeDecisionNotReceiptShort,
              )
            else if (!isSender && travelerAmount != null)
              travelerAmount.isPositive
                  ? AppRow(
                      icon: Icons.account_balance_outlined,
                      title: l.disputeSentLikeOtherPayTitle,
                      subtitle: l.disputeFollowInYourMoney,
                      onTap: () => context.pushNamed(Routes.profilePayouts),
                    )
                  : AppRow(
                      icon: Icons.info_outline_rounded,
                      title: l.disputeNoPayoutSentTitle,
                      subtitle: l.disputeDecisionNotReceiptShort,
                    ),
            AppRow(
              icon: Icons.receipt_long_outlined,
              title: l.requestDetails,
              subtitle: l.disputeDetailsDecidedRowSubtitle(caseRef),
              onTap: onOpenDetails,
            ),
          ],
        ),
        if ((isSender && senderAmount == null) ||
            (!isSender &&
                (travelerAmount == null || travelerAmount.isPositive))) ...[
          const SizedBox(height: AppSpace.md),
          HintLine(text: l.disputeDecisionNotReceiptShort),
        ],
      ],
    );
  }
}

class _SectionLabel extends StatelessWidget {
  const _SectionLabel({required this.title});

  final String title;

  @override
  Widget build(BuildContext context) => Semantics(
    header: true,
    child: Text(
      title,
      style: Theme.of(
        context,
      ).textTheme.titleSmall?.copyWith(color: context.colors.textSecondary),
    ),
  );
}

class _DisputeDetailsPage extends StatelessWidget {
  const _DisputeDetailsPage({
    required this.dispute,
    required this.deal,
    required this.viewerIsSender,
    required this.isSender,
    required this.evidenceTitle,
    required this.otherName,
    required this.onView,
  });

  final Dispute dispute;
  final Deal? deal;
  final bool? viewerIsSender;
  final bool isSender;
  final String evidenceTitle;
  final String otherName;
  final void Function(DisputeEvidence) onView;

  @override
  Widget build(BuildContext context) {
    final l = L.of(context);
    return AppScaffold(
      topBar: AppTopBar(
        title: l.requestDetails,
        subtitle: _caseReference(dispute),
        showBack: true,
      ),
      body: SingleChildScrollView(
        padding: AppScrollPadding.page(context, top: AppSpace.xs),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _Header(dispute: dispute, viewerIsSender: viewerIsSender),
            _NextSteps(dispute: dispute, isSender: isSender),
            if (!dispute.isActive && dispute.evidence.isNotEmpty) ...[
              SectionHeader(title: evidenceTitle),
              _Evidence(
                dispute: dispute,
                busy: false,
                progress: 0,
                editable: false,
                onAddNote: () {},
                onAddPhoto: () {},
                onView: onView,
              ),
            ],
            _Timeline(dispute: dispute),
            if (deal != null) ...[
              const SizedBox(height: AppSpace.lg),
              AppRowCard(children: [ParcelRow(deal: deal!)]),
              const SizedBox(height: AppSpace.sm),
              AppButton(
                label: l.disputeViewDelivery,
                variant: AppButtonVariant.secondary,
                onPressed: () => context.openDeal(deal!.id),
              ),
            ],
            const SizedBox(height: AppSpace.md),
            SupportEntryRow(
              subtitle: l.supportOnlyWeRead(otherName),
              onTap: () => context.openSupport(dealId: dispute.dealId),
            ),
          ],
        ),
      ),
    );
  }
}

/// What the server's status means next, and the one action it asks for. Never
/// a fabricated process: every sentence follows the server's own status.
class _NextSteps extends StatelessWidget {
  const _NextSteps({required this.dispute, required this.isSender});

  final Dispute dispute;
  final bool isSender;

  @override
  Widget build(BuildContext context) {
    final l = L.of(context);
    final text = Theme.of(context).textTheme;
    final c = context.colors;
    final next = switch (dispute.status) {
      DisputeStatus.open => l.disputeNextOpen,
      DisputeStatus.awaitingEvidence => l.disputeNextAwaitingEvidence,
      DisputeStatus.underReview => l.disputeNextUnderReview,
      DisputeStatus.resolved => l.disputeNextResolved,
      DisputeStatus.closed => l.disputeNextClosed,
      DisputeStatus.unknown => l.disputeNextUnknown,
    };
    final needsEvidence =
        dispute.status == DisputeStatus.awaitingEvidence &&
        dispute.canAddEvidence;
    final action = needsEvidence
        ? l.disputeActionAddEvidence
        : l.disputeNoActionNeeded;
    final hasAmount = isSender
        ? dispute.senderRefund != null
        : dispute.travelerPayout != null;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SectionHeader(title: l.disputeWhatHappensNext),
        InfoNotice(message: next, icon: Icons.info_outline_rounded),
        if (!dispute.isActive && dispute.hasResolution && hasAmount) ...[
          const SizedBox(height: AppSpace.sm),
          HintLine(text: l.disputeAmountsExplainer),
        ],
        const SizedBox(height: AppSpace.lg),
        SectionHeader(title: l.disputeRequiredActions),
        Text(action, style: text.bodyMedium?.copyWith(color: c.textSecondary)),
      ],
    );
  }
}

class _Header extends StatelessWidget {
  const _Header({required this.dispute, required this.viewerIsSender});

  final Dispute dispute;
  final bool? viewerIsSender;

  @override
  Widget build(BuildContext context) {
    final l = L.of(context);
    final c = context.colors;
    final locale = Localizations.localeOf(context);
    final copy = disputeStatusCopy(context, dispute.status);
    final isSender = viewerIsSender ?? true;

    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: double.infinity,
            child: Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: AppSpace.sm,
              runSpacing: AppSpace.xs,
              children: [
                Text(
                  disputeCategoryLabel(
                    context,
                    dispute.category,
                    viewerIsSender: isSender,
                  ),
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                StatusPill(
                  label: copy.label,
                  tone: copy.tone,
                  icon: copy.icon,
                  compact: true,
                ),
              ],
            ),
          ),
          const SizedBox(height: AppSpace.md),
          DetailRow(
            label: l.disputeCaseReference,
            value: Text(_caseReference(dispute)),
          ),
          if (dispute.trackingNumber != null) ...[
            const SizedBox(height: AppSpace.lg),
            TrackingNumberView(number: dispute.trackingNumber),
          ],
          const SizedBox(height: AppSpace.lg),
          if (dispute.reasonText.isNotEmpty) ...[
            Text(
              l.disputeReasonLabel,
              style: Theme.of(
                context,
              ).textTheme.labelSmall?.copyWith(color: c.textTertiary),
            ),
            const SizedBox(height: AppSpace.xs),
            Text(
              dispute.reasonText,
              style: Theme.of(context).textTheme.bodyMedium,
            ),
            const SizedBox(height: AppSpace.lg),
          ],
          if (dispute.openedByRole != null)
            DetailRow(
              label: l.disputeOpenedByLabel,
              value: Text(
                dispute.openedByRole == 'sender'
                    ? l.disputeOpenedBySender
                    : l.disputeOpenedByTraveler,
              ),
            ),
          if (dispute.openedAt != null)
            DetailRow(
              label: l.disputeOpenedAtLabel,
              value: Text(LocaleFormats.dateTime(locale, dispute.openedAt!)),
            ),
          if (dispute.protectionEndsAt != null)
            DetailRow(
              label: l.disputeProtectionEndsLabel,
              value: Text(
                LocaleFormats.dateTime(locale, dispute.protectionEndsAt!),
              ),
            ),
          if (dispute.resolvedAt != null)
            DetailRow(
              label: l.disputeDecidedTitle,
              value: Text(LocaleFormats.dateTime(locale, dispute.resolvedAt!)),
            ),
          if (dispute.closedAt != null)
            DetailRow(
              label: l.disputeStatusClosed,
              value: Text(LocaleFormats.dateTime(locale, dispute.closedAt!)),
            ),
        ],
      ),
    );
  }
}

class _Evidence extends StatelessWidget {
  const _Evidence({
    required this.dispute,
    required this.busy,
    required this.progress,
    required this.editable,
    required this.onAddNote,
    required this.onAddPhoto,
    required this.onView,
  });

  final Dispute dispute;
  final bool busy;
  final double progress;
  final bool editable;
  final VoidCallback onAddNote;
  final VoidCallback onAddPhoto;
  final void Function(DisputeEvidence) onView;

  @override
  Widget build(BuildContext context) {
    final l = L.of(context);
    final c = context.colors;
    final canAdd =
        editable &&
        dispute.canAddEvidence &&
        dispute.evidence.length < _maxEvidenceItems;

    final photos = [
      for (final item in dispute.evidence)
        if (item.kind == EvidenceKind.photo) item,
    ];
    final others = [
      for (final item in dispute.evidence)
        if (item.kind != EvidenceKind.photo) item,
    ];
    final quiet = Theme.of(
      context,
    ).textTheme.bodySmall?.copyWith(color: c.textSecondary);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (photos.isNotEmpty || canAdd)
          GridView.count(
            crossAxisCount: 3,
            mainAxisSpacing: AppSpace.sm,
            crossAxisSpacing: AppSpace.sm,
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            padding: EdgeInsets.zero,
            childAspectRatio: 1,
            children: [
              for (final item in photos)
                _PhotoTile(evidence: item, onView: () => onView(item)),
              if (canAdd) _AddTile(onTap: busy ? null : onAddPhoto),
            ],
          )
        else if (dispute.evidence.isEmpty)
          Text(l.disputeEvidenceNone, style: quiet),
        if (busy) ...[
          const SizedBox(height: AppSpace.md),
          Semantics(
            liveRegion: true,
            label: l.disputeUploading((progress * 100).round()),
            child: LinearProgressIndicator(
              value: progress == 0 ? null : progress,
            ),
          ),
        ],
        if (others.isNotEmpty || canAdd) ...[
          const SizedBox(height: AppSpace.md),
          AppRowCard(
            children: [
              for (final item in others)
                _EvidenceRow(evidence: item, onView: () => onView(item)),
              if (canAdd)
                AppRow(
                  icon: Icons.edit_outlined,
                  title: l.disputeAddFewWords,
                  onTap: busy ? null : onAddNote,
                ),
            ],
          ),
        ],
        if (editable && !dispute.canAddEvidence) ...[
          const SizedBox(height: AppSpace.md),
          HintLine(text: l.disputeEvidenceClosedBody),
        ] else if (editable &&
            dispute.evidence.length >= _maxEvidenceItems) ...[
          const SizedBox(height: AppSpace.md),
          InfoNotice(
            message: l.disputeEvidenceLimitReached,
            tone: StatusTone.waiting,
            icon: Icons.info_outline_rounded,
          ),
        ],
        if (dispute.evidence.isNotEmpty) ...[
          const SizedBox(height: AppSpace.sm),
          Text(
            l.disputeEvidenceCount(dispute.evidence.length, _maxEvidenceItems),
            style: quiet,
          ),
        ],
      ],
    );
  }
}

/// A photo already with Wassla; a tap opens it whole. Without a picture to
/// show (still loading, deleted, offline) the tile keeps its place.
class _PhotoTile extends ConsumerWidget {
  const _PhotoTile({required this.evidence, required this.onView});

  final DisputeEvidence evidence;
  final VoidCallback onView;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = L.of(context);
    final c = context.colors;
    final url = evidence.hasFile
        ? ref
              .watch(
                _evidencePhotoProvider((
                  disputeId: evidence.disputeId,
                  evidenceId: evidence.id,
                )),
              )
              .value
        : null;
    final placeholder = Center(
      child: Icon(Icons.image_outlined, size: 32, color: c.textTertiary),
    );
    return Semantics(
      button: evidence.hasFile,
      label: [
        l.disputeEvidenceKindPhoto,
        l.disputeSent,
        if (evidence.hasFile) l.disputeEvidenceView,
      ].join(', '),
      onTap: evidence.hasFile ? onView : null,
      child: ExcludeSemantics(
        child: Material(
          color: c.surfaceSunken,
          borderRadius: AppRadius.rMd,
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: evidence.hasFile ? onView : null,
            child: url == null || url.isEmpty
                ? placeholder
                : LayoutBuilder(
                    builder: (context, box) => Image.network(
                      url,
                      fit: BoxFit.cover,
                      cacheWidth: decodeWidthFor(context, box.maxWidth),
                      errorBuilder: (_, _, _) => placeholder,
                    ),
                  ),
          ),
        ),
      ),
    );
  }
}

class _AddTile extends StatelessWidget {
  const _AddTile({required this.onTap});

  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final l = L.of(context);
    final c = context.colors;
    return Semantics(
      button: true,
      enabled: onTap != null,
      label: l.disputeAddPhoto,
      onTap: onTap,
      child: ExcludeSemantics(
        child: CustomPaint(
          painter: _DashedBorderPainter(
            color: c.info.withValues(alpha: 0.45),
            radius: AppRadius.md,
          ),
          child: Material(
            color: c.infoSoft,
            borderRadius: AppRadius.rMd,
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: onTap,
              child: Center(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.add_rounded, size: 28, color: c.info),
                      Text(
                        l.actionAdd,
                        style: Theme.of(
                          context,
                        ).textTheme.labelLarge?.copyWith(color: c.info),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _DashedBorderPainter extends CustomPainter {
  const _DashedBorderPainter({required this.color, required this.radius});

  final Color color;
  final double radius;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.4;
    final path = Path()
      ..addRRect(
        RRect.fromRectAndRadius(Offset.zero & size, Radius.circular(radius)),
      );
    for (final PathMetric metric in path.computeMetrics()) {
      for (var d = 0.0; d < metric.length; d += 8) {
        canvas.drawPath(metric.extractPath(d, d + 4), paint);
      }
    }
  }

  @override
  bool shouldRepaint(_DashedBorderPainter old) =>
      old.color != color || old.radius != radius;
}

class _EvidenceRow extends StatelessWidget {
  const _EvidenceRow({required this.evidence, required this.onView});

  final DisputeEvidence evidence;
  final VoidCallback onView;

  @override
  Widget build(BuildContext context) {
    final l = L.of(context);
    final c = context.colors;
    final locale = Localizations.localeOf(context);
    final isVideo =
        evidence.kind == EvidenceKind.photo ||
        evidence.kind == EvidenceKind.video;
    final note = (evidence.text ?? '').trim();

    return AppRow(
      icon: isVideo ? Icons.videocam_outlined : Icons.notes_rounded,
      title: isVideo
          ? l.disputeEvidenceKindVideo
          : (note.isNotEmpty
                ? l.scheduleQuote(note)
                : l.disputeEvidenceKindText),
      subtitle: evidence.createdAt == null
          ? null
          : LocaleFormats.dateTime(locale, evidence.createdAt!),
      trailing: evidence.hasFile
          ? Text(
              l.disputeEvidenceView,
              style: Theme.of(
                context,
              ).textTheme.labelMedium?.copyWith(color: c.brandInk),
            )
          : null,
      onTap: evidence.hasFile ? onView : null,
    );
  }
}

class _Timeline extends StatelessWidget {
  const _Timeline({required this.dispute});

  final Dispute dispute;

  @override
  Widget build(BuildContext context) {
    final l = L.of(context);
    final c = context.colors;
    final locale = Localizations.localeOf(context);
    if (dispute.events.isEmpty) return const SizedBox.shrink();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SectionHeader(title: l.disputeTimelineTitle),
        for (final event in dispute.events)
          Padding(
            padding: const EdgeInsets.only(bottom: AppSpace.md),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Padding(
                  padding: EdgeInsets.only(top: AppSpace.xs),
                  child: StatusDot(tone: StatusTone.neutral),
                ),
                const SizedBox(width: AppSpace.md),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        _describe(context, event),
                        style: Theme.of(context).textTheme.bodyMedium,
                      ),
                      if (event.createdAt != null) ...[
                        const SizedBox(height: AppSpace.xs),
                        Text(
                          LocaleFormats.dateTime(locale, event.createdAt!),
                          style: Theme.of(context).textTheme.bodySmall
                              ?.copyWith(color: c.textTertiary),
                        ),
                      ],
                    ],
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }

  /// Built from the event's kind and its allowlisted payload — never from a
  /// server-authored sentence, which would neither translate nor be safe to
  /// show a party.
  String _describe(BuildContext context, DisputeEvent event) {
    final l = L.of(context);
    return switch (event.kind) {
      'opened' => l.disputeEventOpened,
      'status_changed' => l.disputeEventStatusChanged(
        _statusLabel(context, event.payload['status']),
      ),
      'evidence_added' => l.disputeEventEvidenceAdded,
      'resolved' => l.disputeEventResolved,
      'closed' => l.disputeEventClosed,
      'payout_frozen' => l.disputeEventPayoutFrozen,
      'note' => l.disputeEventNote,
      _ => l.disputeEventOther,
    };
  }

  String _statusLabel(BuildContext context, Object? raw) {
    final status = switch (raw) {
      'open' => DisputeStatus.open,
      'awaiting_evidence' => DisputeStatus.awaitingEvidence,
      'under_review' => DisputeStatus.underReview,
      'resolved' => DisputeStatus.resolved,
      'closed' => DisputeStatus.closed,
      _ => DisputeStatus.unknown,
    };
    return disputeStatusCopy(context, status).label;
  }
}

class _NoteSheet extends StatefulWidget {
  const _NoteSheet();

  @override
  State<_NoteSheet> createState() => _NoteSheetState();
}

class _NoteSheetState extends State<_NoteSheet> {
  final _controller = TextEditingController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l = L.of(context);
    return AppSheet(
      title: l.disputeAddNote,
      footer: AppButton(
        label: l.actionAdd,
        onPressed: () {
          final text = _controller.text.trim();
          if (text.isEmpty) return;
          Navigator.of(context).pop(text);
        },
      ),
      child: AppTextField(
        label: l.disputeAddNote,
        controller: _controller,
        hint: l.disputeEvidenceNoteHint,
        maxLines: 6,
        minLines: 4,
        maxLength: 2000,
        autofocus: true,
      ),
    );
  }
}
