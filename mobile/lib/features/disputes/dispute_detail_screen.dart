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

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart' show ImageSource, XFile;
import 'package:url_launcher/url_launcher.dart';

import '../deals/deal_parts.dart' show ParcelRow, otherPerson;
import '../support/support_widgets.dart';
import '../../app/app_state.dart';
import '../../app/router.dart';
import '../../core/money/local_prices.dart';
import '../../core/api/api_exception.dart';
import '../../core/media/pick_guard.dart';
import '../../core/media/pick_blocked_message.dart';
import '../../core/format/locale_formats.dart';
import '../../core/live/live_updates.dart';
import '../../core/session/session.dart';
import '../../data/repositories.dart';
import '../../design/components/feedback.dart';
import '../../design/components/images.dart';
import '../../design/components/forms.dart';
import '../../design/components/money.dart';
import '../../design/components/navigation.dart';
import '../../design/components/primitives.dart';
import '../../design/components/tracking.dart';
import '../../design/components/sheets.dart';
import '../../design/components/status.dart';
import '../../design/layout/app_scaffold.dart';
import '../../design/tokens.dart';
import '../../domain/dispute.dart';
import '../../l10n/app_localizations.dart';
import '../common/status_copy.dart';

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

  @override
  Widget build(BuildContext context) {
    final l = L.of(context);
    final accountId = ref.watch(
      accountProvider.select((account) => account?.id),
    );
    final dispute = ref.watch(_disputeProvider(widget.disputeId));

    final loaded = dispute.value;
    final collecting = loaded?.canAddEvidence ?? false;
    final canAddPhoto =
        collecting && loaded!.evidence.length < _maxEvidenceItems;

    return AppScaffold(
      topBar: AppTopBar(
        title: collecting ? l.disputeShowTitle : l.disputeDetailTitle,
        subtitle: collecting ? l.disputeShowBody : null,
        showBack: true,
      ),
      footer: canAddPhoto
          ? Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                AppButton(
                  label: l.disputeAddPhoto,
                  icon: Icons.photo_camera_outlined,
                  isLoading: _busy,
                  onPressed: _addPhoto,
                ),
                const SizedBox(height: AppSpace.xs),
                AppButton(
                  label: l.disputeDone,
                  variant: AppButtonVariant.tertiary,
                  onPressed: () => Navigator.of(context).maybePop(),
                ),
              ],
            )
          : null,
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
            final isSender = _viewerIsSender(data, accountId);
            final deal = ref.watch(dealDetailProvider(data.dealId)).value;
            final evidence = _Evidence(
              dispute: data,
              busy: _busy,
              progress: _progress,
              onAddNote: _addNote,
              onAddPhoto: _addPhoto,
              onView: _view,
            );
            return LocalMoney.paid(
              rate: deal?.paidRate,
              child: SingleChildScrollView(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: canAddPhoto
                    ? AppScrollPadding.pageWithFooter(context, top: AppSpace.xs)
                    : AppScrollPadding.page(context, top: AppSpace.xs),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    // While they can still show something, that comes first;
                    // afterwards the outcome does.
                    if (collecting) ...[
                      evidence,
                      const SizedBox(height: AppSpace.lg),
                    ],
                    _Outcome(dispute: data, isSender: isSender ?? true),
                    _NextSteps(dispute: data),
                    if (data.hasResolution)
                      _Settlement(
                        dispute: data,
                        isSender: isSender ?? (data.travelerPayout == null),
                      ),
                    const SizedBox(height: AppSpace.xxl),
                    _Header(dispute: data, viewerIsSender: isSender),
                    if (!collecting) ...[
                      SectionHeader(title: l.disputeEvidenceTitle),
                      evidence,
                    ],
                    _Timeline(dispute: data),
                    const SizedBox(height: AppSpace.lg),
                    _CaseDelivery(dealId: data.dealId),
                    const SizedBox(height: AppSpace.md),
                    _DisputeSupportRow(dealId: data.dealId),
                  ],
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}

/// A party's dispute is visible to both sides; the opener's role and user on
/// the payload tell the other party which role the viewer holds.
bool? _viewerIsSender(Dispute dispute, int? accountId) {
  if (accountId == null || dispute.openedById == null) return null;
  return switch (dispute.openedByRole) {
    'sender' => accountId == dispute.openedById,
    'traveler' => accountId != dispute.openedById,
    _ => null,
  };
}

/// The support chat, private from the other party in the dispute.
class _DisputeSupportRow extends ConsumerWidget {
  const _DisputeSupportRow({required this.dealId});

  final int dealId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = L.of(context);
    final deal = ref.watch(dealDetailProvider(dealId)).value;
    final accountId = ref.watch(accountProvider.select((a) => a?.id));
    final name = deal == null
        ? l.supportOtherPerson
        : otherPerson(
            l,
            deal,
            isSender: accountId != null && deal.isSender(accountId),
          );
    return SupportEntryRow(
      subtitle: l.supportOnlyWeRead(name),
      onTap: () => context.openSupport(dealId: dealId),
    );
  }
}

/// The delivery this case belongs to, once its read has arrived.
class _CaseDelivery extends ConsumerWidget {
  const _CaseDelivery({required this.dealId});

  final int dealId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final deal = ref.watch(dealDetailProvider(dealId)).value;
    if (deal == null) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AppRowCard(children: [ParcelRow(deal: deal)]),
        const SizedBox(height: AppSpace.sm),
        AppButton(
          label: L.of(context).disputeViewDelivery,
          variant: AppButtonVariant.secondary,
          onPressed: () => context.openDeal(deal.id),
        ),
      ],
    );
  }
}

/// What the server's status means next, and the one action it asks for. Never
/// a fabricated process: every sentence follows the server's own status.
class _NextSteps extends StatelessWidget {
  const _NextSteps({required this.dispute});

  final Dispute dispute;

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

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SectionHeader(title: l.disputeWhatHappensNext),
        InfoNotice(message: next, icon: Icons.info_outline_rounded),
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
            value: Text(
              (dispute.publicReference ?? '').trim().isNotEmpty
                  ? dispute.publicReference!.trim()
                  : '#${dispute.id}',
            ),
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
        ],
      ),
    );
  }
}

/// Where the money stands, in one notice.
///
/// `payout_frozen` records that this dispute froze the payout once; only an
/// active dispute is still holding it. Once resolved, it states the outcome
/// instead of a stale hold.
class _Outcome extends StatelessWidget {
  const _Outcome({required this.dispute, required this.isSender});

  final Dispute dispute;
  final bool isSender;

  @override
  Widget build(BuildContext context) {
    final l = L.of(context);
    if (dispute.isActive && dispute.payoutFrozen) {
      return InfoNotice(
        title: isSender
            ? l.disputePayoutFrozenTitle
            : l.disputePayoutFrozenTravelerTitle,
        message: l.disputeFreezesPayoutBody,
        tone: StatusTone.progress,
        icon: Icons.pause_circle_outline_rounded,
      );
    }
    if (!dispute.isActive && dispute.hasResolution) {
      return InfoNotice(
        title: l.disputeDecidedTitle,
        message: switch (dispute.resolution) {
          DisputeResolution.fullSenderRefund =>
            isSender
                ? l.disputeOutcomeRefundedSender
                : l.disputeOutcomeRefundedTraveler,
          DisputeResolution.fullTravelerPayout =>
            isSender
                ? l.disputeOutcomeTravelerPaidSender
                : l.disputeOutcomeTravelerPaidTraveler,
          DisputeResolution.partialSplit =>
            isSender
                ? l.disputeOutcomeSplitSender
                : l.disputeOutcomeSplitTraveler,
          DisputeResolution.unknown => l.disputeResolutionTitle,
        },
        tone: StatusTone.good,
        icon: Icons.check_circle_outline_rounded,
      );
    }
    return dispute.payoutAlreadySettled
        ? InfoNotice(message: l.disputePayoutSettledBody)
        : const SizedBox.shrink();
  }
}

/// The amounts the platform decided. Rendered, never derived.
class _Settlement extends StatelessWidget {
  const _Settlement({required this.dispute, required this.isSender});

  final Dispute dispute;
  final bool isSender;

  @override
  Widget build(BuildContext context) {
    final l = L.of(context);

    final outcome = switch (dispute.resolution) {
      DisputeResolution.fullSenderRefund => l.disputeResolutionRefunded,
      DisputeResolution.fullTravelerPayout => l.disputeResolutionTravelerPaid,
      DisputeResolution.partialSplit => l.disputeResolutionPartial,
      DisputeResolution.unknown => l.disputeResolutionTitle,
    };

    final lines = <MoneyLine>[
      if (dispute.collectedTotal != null)
        MoneyLine(label: l.moneyTotalPaid, amount: dispute.collectedTotal!),
      if (dispute.travelerPayout != null)
        MoneyLine.total(
          label: l.moneyYouReceive,
          amount: dispute.travelerPayout!,
        ),
      if (dispute.senderRefund != null)
        MoneyLine.total(
          label: l.moneyRefundToYou,
          amount: dispute.senderRefund!,
        ),
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SectionHeader(title: l.disputeAmountsTitle, subtitle: outcome),
        if (lines.isNotEmpty)
          MoneyBreakdown(
            side: isSender ? MoneySide.pays : MoneySide.earns,
            explainer: l.disputeAmountsExplainer,
            lines: lines,
          ),
        const SizedBox(height: AppSpace.md),
        InfoNotice(
          message: l.disputeDecisionNotReceipt,
          icon: Icons.info_outline_rounded,
        ),
        if (dispute.resolutionNote != null &&
            dispute.resolutionNote!.isNotEmpty) ...[
          const SizedBox(height: AppSpace.lg),
          AppInsetGroup(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  l.disputeResolutionNoteLabel,
                  style: Theme.of(context).textTheme.labelSmall?.copyWith(
                    color: context.colors.textTertiary,
                  ),
                ),
                const SizedBox(height: AppSpace.xs),
                Text(
                  dispute.resolutionNote!,
                  style: Theme.of(context).textTheme.bodyMedium,
                ),
              ],
            ),
          ),
        ],
      ],
    );
  }
}

class _Evidence extends StatelessWidget {
  const _Evidence({
    required this.dispute,
    required this.busy,
    required this.progress,
    required this.onAddNote,
    required this.onAddPhoto,
    required this.onView,
  });

  final Dispute dispute;
  final bool busy;
  final double progress;
  final VoidCallback onAddNote;
  final VoidCallback onAddPhoto;
  final void Function(DisputeEvidence) onView;

  @override
  Widget build(BuildContext context) {
    final l = L.of(context);
    final c = context.colors;
    final canAdd =
        dispute.canAddEvidence && dispute.evidence.length < _maxEvidenceItems;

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
            crossAxisCount: 2,
            mainAxisSpacing: AppSpace.md,
            crossAxisSpacing: AppSpace.md,
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            padding: EdgeInsets.zero,
            childAspectRatio: 1.25,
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
        for (final item in others) ...[
          const SizedBox(height: AppSpace.md),
          _EvidenceRow(evidence: item, onView: () => onView(item)),
        ],
        if (canAdd) ...[
          const SizedBox(height: AppSpace.sm),
          AppButton(
            label: l.disputeAddNote,
            variant: AppButtonVariant.tertiary,
            icon: Icons.edit_outlined,
            onPressed: busy ? null : onAddNote,
          ),
        ] else if (!dispute.canAddEvidence) ...[
          const SizedBox(height: AppSpace.md),
          HintLine(text: l.disputeEvidenceClosedBody),
        ] else ...[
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
      child: Icon(Icons.image_outlined, size: 40, color: c.textTertiary),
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
            child: Stack(
              fit: StackFit.expand,
              children: [
                if (url == null || url.isEmpty)
                  placeholder
                else
                  LayoutBuilder(
                    builder: (context, box) => Image.network(
                      url,
                      fit: BoxFit.cover,
                      cacheWidth: decodeWidthFor(context, box.maxWidth),
                      errorBuilder: (_, _, _) => placeholder,
                    ),
                  ),
                PositionedDirectional(
                  start: AppSpace.sm,
                  top: AppSpace.sm,
                  child: StatusPill(
                    label: l.disputeSent,
                    tone: StatusTone.good,
                    icon: Icons.check_rounded,
                    compact: true,
                  ),
                ),
              ],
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
        child: Material(
          color: Colors.transparent,
          shape: RoundedRectangleBorder(
            borderRadius: AppRadius.rMd,
            side: BorderSide(color: c.hairlineStrong, width: 1.3),
          ),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onTap,
            child: Center(
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.add_rounded, size: 30, color: c.info),
                    Text(
                      l.actionAdd,
                      style: Theme.of(
                        context,
                      ).textTheme.titleSmall?.copyWith(color: c.info),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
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

    final (label, icon) = switch (evidence.kind) {
      EvidenceKind.photo || EvidenceKind.video => (
        l.disputeEvidenceKindVideo,
        Icons.videocam_outlined,
      ),
      EvidenceKind.text ||
      EvidenceKind.unknown => (l.disputeEvidenceKindText, Icons.notes_rounded),
    };

    return AppCard(
      // Only a file has somewhere to go; a note is already on screen.
      onTap: evidence.hasFile ? onView : null,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: AppIconSize.medium, color: c.textTertiary),
          const SizedBox(width: AppSpace.md),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label,
                  style: Theme.of(
                    context,
                  ).textTheme.labelMedium?.copyWith(color: c.textSecondary),
                ),
                if (evidence.text != null && evidence.text!.isNotEmpty) ...[
                  const SizedBox(height: AppSpace.xs),
                  Text(
                    evidence.text!,
                    style: Theme.of(context).textTheme.bodyMedium,
                  ),
                ],
                if (evidence.createdAt != null) ...[
                  const SizedBox(height: AppSpace.xs),
                  Text(
                    LocaleFormats.dateTime(locale, evidence.createdAt!),
                    style: Theme.of(
                      context,
                    ).textTheme.bodySmall?.copyWith(color: c.textTertiary),
                  ),
                ],
              ],
            ),
          ),
          if (evidence.hasFile)
            Text(
              l.disputeEvidenceView,
              style: Theme.of(
                context,
              ).textTheme.labelMedium?.copyWith(color: c.brandInk),
            ),
        ],
      ),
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
