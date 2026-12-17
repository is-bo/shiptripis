/// Problem reports on a delivery: the no-show action and banner, the list of
/// reports, and the sheet that makes one.
///
/// A report is a statement. It cancels nothing, refunds nothing and marks
/// nobody; the sheet says so before it is sent. Which kinds can be reported,
/// and whether the "did not come" window is open, are the server's answers
/// (`DealProblems`): there is no clock and no status test on the phone.
library;

import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart' show ImageSource;

import '../../app/app_state.dart';
import '../../app/router.dart';
import '../../core/api/api_exception.dart';
import '../../core/format/locale_formats.dart';
import '../../core/media/photo_prepare.dart' show sniffImageType;
import '../../core/media/pick_blocked_message.dart';
import '../../core/media/pick_guard.dart';
import '../../core/session/session.dart';
import '../../data/repositories.dart';
import '../../design/components/feedback.dart';
import '../../design/components/forms.dart';
import '../../design/components/primitives.dart';
import '../../design/components/sheets.dart';
import '../../design/components/status.dart';
import '../../design/tokens.dart';
import '../../domain/deal.dart';
import '../../domain/problems.dart';
import '../../l10n/app_localizations.dart';
import '../common/contact_support.dart';

// ---------------------------------------------------------------------------
// Words
// ---------------------------------------------------------------------------

String problemKindLabel(L l, ProblemKind kind) => switch (kind) {
  ProblemKind.senderUnavailable => l.problemKindSenderUnavailable,
  ProblemKind.travelerNoShow => l.problemKindTravelerNoShow,
  ProblemKind.recipientUnavailable => l.problemKindRecipientUnavailable,
  ProblemKind.parcelMismatch => l.problemKindParcelMismatch,
  ProblemKind.parcelDamaged => l.problemKindParcelDamaged,
  ProblemKind.tripDisrupted => l.problemKindTripDisrupted,
  ProblemKind.customsDelay => l.problemKindCustomsDelay,
  ProblemKind.pickupRefused => l.problemKindPickupRefused,
  ProblemKind.parcelLost => l.problemKindParcelLost,
  ProblemKind.parcelStolen => l.problemKindParcelStolen,
  ProblemKind.parcelSeized => l.problemKindParcelSeized,
  ProblemKind.parcelDelayed => l.problemKindParcelDelayed,
  ProblemKind.notDelivered => l.problemKindNotDelivered,
  ProblemKind.other => l.problemKindOther,
};

IconData _kindIcon(ProblemKind kind) => switch (kind) {
  ProblemKind.senderUnavailable ||
  ProblemKind.travelerNoShow => Icons.person_off_outlined,
  ProblemKind.recipientUnavailable => Icons.home_work_outlined,
  ProblemKind.parcelMismatch => Icons.compare_arrows_rounded,
  ProblemKind.parcelDamaged => Icons.broken_image_outlined,
  ProblemKind.tripDisrupted => Icons.flight_land_rounded,
  ProblemKind.customsDelay => Icons.assured_workload_outlined,
  ProblemKind.pickupRefused => Icons.do_not_disturb_alt_outlined,
  ProblemKind.parcelLost => Icons.search_off,
  ProblemKind.parcelStolen => Icons.lock_open_outlined,
  ProblemKind.parcelSeized => Icons.gavel_outlined,
  ProblemKind.parcelDelayed => Icons.schedule_outlined,
  ProblemKind.notDelivered => Icons.inventory_2_outlined,
  ProblemKind.other => Icons.more_horiz_rounded,
};

/// The report's state in the words of the person who made it or read it.
({String label, StatusTone tone, IconData icon}) _statusCopy(
  L l,
  ProblemStatus status,
) => switch (status) {
  ProblemStatus.open || ProblemStatus.unknown => (
    label: l.problemStatusOpen,
    tone: StatusTone.waiting,
    icon: Icons.hourglass_empty_rounded,
  ),
  ProblemStatus.escalated => (
    label: l.problemStatusEscalated,
    tone: StatusTone.action,
    icon: Icons.support_agent_rounded,
  ),
  ProblemStatus.acknowledged => (
    label: l.problemStatusAcknowledged,
    tone: StatusTone.progress,
    icon: Icons.visibility_outlined,
  ),
  ProblemStatus.closed => (
    label: l.problemStatusClosed,
    tone: StatusTone.neutral,
    icon: Icons.check_circle_outline_rounded,
  ),
};

/// A refusal in the user's terms, or null for the generic failure copy.
String? problemFailureMessage(L l, ApiException error) {
  if (error.kind == ApiFailureKind.offline ||
      error.kind == ApiFailureKind.timeout) {
    return l.problemErrorOffline;
  }
  return switch (error.code.raw) {
    'no_show_report_not_allowed' => l.problemErrorNoShowClosed,
    'problem_kind_not_allowed_for_role' ||
    'problem_report_not_allowed' => l.problemErrorNotAllowed,
    'problem_claim_invalid' => l.problemClaimInvalid,
    'problem_report_conflict' => l.problemDuplicate,
    'reason_required' => l.problemRefuseReason,
    'problem_note_too_long' => l.problemErrorNoteTooLong,
    'not_a_party' => l.stateForbiddenBody,
    _ => null,
  };
}

// ---------------------------------------------------------------------------
// The no-show card and banner, above the delivery's actions
// ---------------------------------------------------------------------------

/// "The sender did not come" / "The traveler did not come", the report's state
/// once it is made, and the banner the other person sees.
///
/// Renders nothing while the server says there is nothing to do or know, and
/// nothing while it loads or fails: a missing optional card must never replace
/// the delivery.
class NoShowBlock extends ConsumerWidget {
  const NoShowBlock({required this.deal, super.key});

  final Deal deal;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final problems = ref.watch(dealProblemsProvider(deal.id)).value;
    if (problems == null) return const SizedBox.shrink();

    final l = L.of(context);
    final mine = problems.myNoShowReport;
    final against = problems.noShowAgainstMe;
    final canChat = deal.matchId != null;
    void openChat() => context.openChatThread(deal.matchId!, dealId: deal.id);

    final children = <Widget>[
      if (against != null)
        InfoNotice(
          title: problems.isSender
              ? l.noShowAgainstSenderTitle
              : l.noShowAgainstTravelerTitle,
          message: problems.isSender
              ? l.noShowAgainstSenderBody
              : l.noShowAgainstTravelerBody,
          tone: StatusTone.action,
          icon: Icons.person_search_outlined,
          actionLabel: canChat ? l.noShowReplyInChat : null,
          onAction: canChat ? openChat : null,
        ),
      if (mine != null)
        _MyNoShowCard(
          problems: problems,
          report: mine,
          onChat: canChat ? openChat : null,
        ),
      if (problems.canReportNoShow) ...[
        if (against != null) const SizedBox(height: AppSpace.md),
        AppButton(
          label: problems.isSender
              ? l.noShowActionTraveler
              : l.noShowActionSender,
          icon: Icons.person_off_outlined,
          variant: AppButtonVariant.secondary,
          onPressed: () => showProblemSheet(
            context,
            problems: problems,
            fixedKind: problems.noShowKind,
          ),
        ),
      ],
    ];
    if (children.isEmpty) return const SizedBox.shrink();

    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpace.lg),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: children,
      ),
    );
  }
}

class RefuseParcelAction extends ConsumerWidget {
  const RefuseParcelAction({required this.dealId, super.key});

  final int dealId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final problems = ref.watch(dealProblemsProvider(dealId)).value;
    if (problems == null ||
        problems.isSender ||
        !problems.reportableKinds.contains(ProblemKind.pickupRefused)) {
      return const SizedBox.shrink();
    }
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: AppSpace.md),
      child: AppButton(
        label: L.of(context).problemRefuseAction,
        icon: _kindIcon(ProblemKind.pickupRefused),
        variant: AppButtonVariant.secondary,
        onPressed: () => showProblemSheet(
          context,
          problems: problems,
          fixedKind: ProblemKind.pickupRefused,
        ),
      ),
    );
  }
}

/// "Having a problem?" on the pickup and delivery handover screens.
///
/// Offers only what the server allows for this traveller: refusing a parcel at
/// pickup (when the handover screen allows it) and the general problem kinds.
/// The refusal keeps its own fixed-kind sheet; the general option opens the
/// existing problem sheet with the server's reportable kinds.
class HandoverProblemAction extends ConsumerWidget {
  const HandoverProblemAction({
    required this.dealId,
    this.allowRefusal = false,
    super.key,
  });

  final int dealId;
  final bool allowRefusal;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final problems = ref.watch(dealProblemsProvider(dealId)).value;
    if (problems == null || problems.isSender) {
      return const SizedBox.shrink();
    }
    final canRefuse =
        allowRefusal &&
        problems.reportableKinds.contains(ProblemKind.pickupRefused);
    final general = problems.generalKinds;
    if (!canRefuse && general.isEmpty) return const SizedBox.shrink();

    final l = L.of(context);
    return AppButton(
      label: l.dealHavingProblem,
      icon: Icons.help_outline_rounded,
      variant: AppButtonVariant.secondary,
      onPressed: () =>
          _open(context, problems, canRefuse: canRefuse, general: general),
    );
  }

  Future<void> _open(
    BuildContext context,
    DealProblems problems, {
    required bool canRefuse,
    required List<ProblemKind> general,
  }) async {
    final l = L.of(context);
    final choice = await showAppSheet<_ProblemChoice>(
      context,
      builder: (sheetContext) => AppSheet(
        title: l.dealHavingProblem,
        scrollable: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (canRefuse)
              AppButton(
                label: l.problemRefuseAction,
                icon: _kindIcon(ProblemKind.pickupRefused),
                variant: AppButtonVariant.secondary,
                onPressed: () =>
                    Navigator.of(sheetContext).pop(_ProblemChoice.refuse),
              ),
            if (canRefuse && general.isNotEmpty)
              const SizedBox(height: AppSpace.md),
            if (general.isNotEmpty)
              AppButton(
                label: l.problemReportAction,
                icon: Icons.report_problem_outlined,
                variant: AppButtonVariant.secondary,
                onPressed: () =>
                    Navigator.of(sheetContext).pop(_ProblemChoice.report),
              ),
          ],
        ),
      ),
    );
    if (!context.mounted || choice == null) return;
    switch (choice) {
      case _ProblemChoice.refuse:
        await showProblemSheet(
          context,
          problems: problems,
          fixedKind: ProblemKind.pickupRefused,
        );
      case _ProblemChoice.report:
        await showProblemSheet(context, problems: problems);
    }
  }
}

enum _ProblemChoice { refuse, report }

class _MyNoShowCard extends StatelessWidget {
  const _MyNoShowCard({
    required this.problems,
    required this.report,
    required this.onChat,
  });

  final DealProblems problems;
  final ShipmentProblem report;
  final VoidCallback? onChat;

  @override
  Widget build(BuildContext context) {
    final l = L.of(context);
    final text = Theme.of(context).textTheme;
    final status = _statusCopy(l, report.status);

    return AppCard(
      accent: status.tone,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  problems.isSender
                      ? l.noShowReportedTraveler
                      : l.noShowReportedSender,
                  style: text.titleSmall,
                ),
              ),
              const SizedBox(width: AppSpace.sm),
              StatusPill(
                label: status.label,
                tone: status.tone,
                icon: status.icon,
                compact: true,
              ),
            ],
          ),
          const SizedBox(height: AppSpace.sm),
          Text(l.noShowNextBody, style: text.bodyMedium),
          if (onChat != null) ...[
            const SizedBox(height: AppSpace.md),
            AppButton(
              label: l.noShowMessageInChat,
              icon: Icons.forum_outlined,
              variant: AppButtonVariant.tertiary,
              onPressed: onChat,
            ),
          ],
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// The list, and "Report a problem"
// ---------------------------------------------------------------------------

/// Every report on the delivery, and the button for a new one. Hidden when
/// there is neither.
class ProblemsSection extends ConsumerWidget {
  const ProblemsSection({required this.dealId, this.trackingNumber, super.key});

  final int dealId;
  final String? trackingNumber;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final problems = ref.watch(dealProblemsProvider(dealId)).value;
    if (problems == null) return const SizedBox.shrink();

    final general = problems.generalKinds;
    if (problems.reports.isEmpty && general.isEmpty) {
      return const SizedBox.shrink();
    }

    final l = L.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpace.lg),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (problems.reports.isNotEmpty) ...[
            SectionHeader(title: l.problemsTitle),
            for (final report in problems.reports) ...[
              _ReportCard(report: report, problems: problems),
              const SizedBox(height: AppSpace.sm),
            ],
          ],
          if (general.isNotEmpty) ...[
            const SizedBox(height: AppSpace.xs),
            AppButton(
              label: l.problemReportAction,
              icon: Icons.report_problem_outlined,
              variant: AppButtonVariant.tertiary,
              onPressed: () => showProblemSheet(context, problems: problems),
            ),
          ],
          ContactSupportButton(trackingNumber: trackingNumber),
        ],
      ),
    );
  }
}

class _ReportCard extends StatelessWidget {
  const _ReportCard({required this.report, required this.problems});

  final DealProblems problems;

  final ShipmentProblem report;

  @override
  Widget build(BuildContext context) {
    final l = L.of(context);
    final locale = Localizations.localeOf(context);
    final text = Theme.of(context).textTheme;
    final c = context.colors;
    final status = _statusCopy(l, report.status);

    return Semantics(
      container: true,
      child: AppCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(
                  _kindIcon(report.kind),
                  size: AppIconSize.medium,
                  color: c.textSecondary,
                ),
                const SizedBox(width: AppSpace.md),
                Expanded(
                  child: Text(
                    problemKindLabel(l, report.kind),
                    style: text.titleSmall,
                  ),
                ),
              ],
            ),
            const SizedBox(height: AppSpace.sm),
            Wrap(
              spacing: AppSpace.sm,
              runSpacing: AppSpace.xs,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                StatusPill(
                  label: status.label,
                  tone: status.tone,
                  icon: status.icon,
                  compact: true,
                ),
                Text(
                  [
                    report.reportedByMe
                        ? l.problemReportedByYou
                        : l.problemReportedByOther,
                    ?switch (report.stage) {
                      'before_pickup' => l.problemBeforePickup,
                      'in_transit' => l.problemInTransit,
                      'delivered' => l.problemDelivered,
                      _ => null,
                    },
                    if (report.createdAt != null)
                      LocaleFormats.dateTime(locale, report.createdAt!),
                  ].join(' · '),
                  style: text.bodySmall?.copyWith(color: c.textTertiary),
                ),
              ],
            ),
            if (report.note.trim().isNotEmpty) ...[
              const SizedBox(height: AppSpace.sm),
              Text(report.note.trim(), style: text.bodyMedium),
            ],
            if (report.claim case final claim?) ...[
              const SizedBox(height: AppSpace.sm),
              Text(
                [
                  switch (report.claimOutcome) {
                    'recorded' => l.problemClaimRecorded,
                    'declined' => l.problemClaimDeclined,
                    _ => l.problemClaimPending,
                  },
                  claim.format(locale),
                ].join(' · '),
                style: text.bodyMedium,
              ),
            ],
            if (report.reportedByMe && report.hasPhoto) ...[
              const SizedBox(height: AppSpace.sm),
              Text(l.problemPhotoAttached, style: text.bodySmall),
            ] else if (report.reportedByMe &&
                report.status.isLive &&
                problems.photoKinds.contains(report.kind))
              AppButton(
                label: l.disputeAddPhoto,
                icon: Icons.add_a_photo_outlined,
                variant: AppButtonVariant.tertiary,
                onPressed: () => showProblemSheet(
                  context,
                  problems: problems,
                  existing: report,
                ),
              ),
          ],
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// The sheet
// ---------------------------------------------------------------------------

Future<void> showProblemSheet(
  BuildContext context, {
  required DealProblems problems,
  ProblemKind? fixedKind,
  ShipmentProblem? existing,
}) => showAppSheet<void>(
  context,
  builder: (_) => _ProblemSheet(
    problems: problems,
    fixedKind: fixedKind,
    existing: existing,
  ),
);

class _ProblemSheet extends ConsumerStatefulWidget {
  const _ProblemSheet({required this.problems, this.fixedKind, this.existing});

  final DealProblems problems;
  final ProblemKind? fixedKind;
  final ShipmentProblem? existing;

  @override
  ConsumerState<_ProblemSheet> createState() => _ProblemSheetState();
}

class _ProblemSheetState extends ConsumerState<_ProblemSheet> {
  final _note = TextEditingController();
  final _claim = TextEditingController();
  late final AccountSession? _session;
  late ShipmentProblem? _saved = widget.existing;
  ProblemKind? _kind;
  ({Uint8List bytes, String type})? _photo;
  bool _busy = false;
  String? _error;

  ProblemKind? get _chosen => _saved?.kind ?? widget.fixedKind ?? _kind;
  bool get _current =>
      mounted &&
      _session != null &&
      ref.read(accountSessionProvider) == _session;
  bool get _canClaim =>
      widget.problems.isSender &&
      widget.problems.claimableKinds.contains(_chosen);

  @override
  void initState() {
    super.initState();
    _session = ref.read(accountSessionProvider);
  }

  @override
  void dispose() {
    _note.dispose();
    _claim.dispose();
    super.dispose();
  }

  Future<void> _pick() async {
    if (_busy || !_current) return;
    final l = L.of(context);
    final source = await showAppSheet<ImageSource>(
      context,
      builder: (_) => AppChoiceSheet<ImageSource>(
        title: l.disputeAddPhoto,
        selected: null,
        options: [
          AppSheetOption(
            value: ImageSource.camera,
            label: l.proofTakePhoto,
            icon: Icons.photo_camera_outlined,
          ),
          AppSheetOption(
            value: ImageSource.gallery,
            label: l.requestItemPhotoFromGallery,
            icon: Icons.photo_library_outlined,
          ),
        ],
      ),
    );
    if (!_current || source == null) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final picked = await ref
          .read(pickGuardProvider)
          .pickImage(
            PickPurpose.problemPhoto,
            source: source,
            imageQuality: 92,
          );
      if (picked == null || !_current) return;
      if (await picked.length() > 10 * 1024 * 1024) {
        _error = l.problemPhotoInvalid;
        return;
      }
      final bytes = await picked.readAsBytes();
      final type = sniffImageType(bytes);
      if (type != 'image/jpeg' && type != 'image/png') {
        _error = l.problemPhotoInvalid;
        return;
      }
      if (_current) _photo = (bytes: bytes, type: type!);
    } on PickBlockedException catch (error) {
      _error = l.pickBlocked(error);
    } on Exception {
      _error = l.profilePhotoPickFailed;
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _send() async {
    final kind = _chosen;
    if (kind == null || _busy || !_current) return;
    final l = L.of(context);
    final dealId = widget.problems.dealId;
    final repo = ref.read(problemRepositoryProvider);
    final photo = _photo;
    int? claim;
    if (_saved == null && _canClaim && _claim.text.trim().isNotEmpty) {
      // Reject oversize input before conversion to integer cents.
      if (RegExp(r'^\d{1,14}([.,]\d{1,2})?$').hasMatch(_claim.text.trim())) {
        claim = AppAmountField.centsOf(_claim);
      }
      if (claim == null || claim < 1 || claim > 9007199254740991) {
        setState(() => _error = l.problemClaimInvalid);
        return;
      }
    }
    if (_saved == null &&
        kind == ProblemKind.pickupRefused &&
        _note.text.trim().isEmpty) {
      setState(() => _error = l.problemRefuseReason);
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      // The report and its private photo have separate receipts. Retry only
      // the upload after a successful report.
      if (_saved == null) {
        final report = await repo.report(
          dealId: dealId,
          kind: kind,
          note: _note.text,
          claimEurCents: claim,
        );
        if (!_current) return;
        ref
          ..invalidate(dealProblemsProvider(dealId))
          ..invalidate(unreadNotificationsProvider)
          ..invalidate(unreadActiveNotificationsProvider);
        if (report == null ||
            report.kind != kind ||
            report.claim?.minorUnits != claim ||
            !report.reportedByMe ||
            report.id <= 0) {
          _error = l.problemErrorNotAllowed;
          return;
        }
        _saved = report;
      }
      if (photo != null) {
        await repo.addPhoto(
          dealId: dealId,
          problemId: _saved!.id,
          bytes: photo.bytes,
          type: photo.type,
        );
        if (!_current) return;
        ref.invalidate(dealProblemsProvider(dealId));
      }
      if (!mounted) return;
      AppSnack.success(
        context,
        photo == null ? l.problemSent : l.problemPhotoAttached,
      );
      Navigator.of(context).pop();
    } on ApiException catch (error) {
      if (!mounted || !_current) return;
      ref.invalidate(dealProblemsProvider(dealId));
      if (_saved != null) {
        switch (error.code.raw) {
          case 'problem_photo_invalid' || 'problem_photo_too_large':
            _photo = null;
            _error = l.problemPhotoInvalid;
          case 'problem_photo_already_attached' ||
              'problem_already_closed' ||
              'problem_photo_not_allowed':
            AppSnack.info(context, l.problemPhotoClosed);
            Navigator.of(context).pop();
          default:
            _error = l.problemPhotoPartial;
        }
      } else {
        _error =
            problemFailureMessage(l, error) ??
            describeFailure(context, error).body;
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = L.of(context);
    final text = Theme.of(context).textTheme;
    final kind = _chosen;
    final noShow = kind?.isNoShow ?? false;
    final refusal = kind == ProblemKind.pickupRefused;
    final attaching = _saved != null;
    final title = attaching
        ? l.problemPhotoReadyTitle
        : refusal
        ? l.problemRefuseAction
        : kind == null
        ? l.problemSheetTitle
        : problemKindLabel(l, kind);
    final canSend = kind != null && (!attaching || _photo != null);

    return AppSheet(
      title: title,
      actions: [
        if (_kind != null && !attaching)
          AppIconButton(
            label: l.actionEdit,
            icon: Icons.edit_outlined,
            onPressed: _busy
                ? null
                : () => setState(() {
                    _kind = null;
                    _claim.clear();
                    _photo = null;
                    _error = null;
                  }),
          ),
      ],
      subtitle: attaching
          ? problemKindLabel(l, kind!)
          : noShow
          ? l.noShowSheetIntro
          : kind == null
          ? l.problemSheetIntro
          : null,
      footer: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (_error != null) ...[
            Semantics(
              liveRegion: true,
              child: Text(
                _error!,
                style: text.bodyMedium?.copyWith(color: context.colors.danger),
              ),
            ),
            const SizedBox(height: AppSpace.md),
          ],
          AppButton(
            label: attaching
                ? l.problemSendPhoto
                : noShow
                ? l.noShowSendAction
                : refusal
                ? l.problemRefuseAction
                : l.problemSendAction,
            isLoading: _busy,
            onPressed: canSend ? _send : null,
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (kind == null)
            for (final option in widget.problems.generalKinds)
              _KindRow(
                kind: option,
                onTap: () => setState(() => _kind = option),
              ),
          if (kind != null && !attaching) ...[
            if (refusal) ...[
              InfoNotice(
                message: l.problemRefuseBody,
                icon: Icons.info_outline_rounded,
              ),
              const SizedBox(height: AppSpace.md),
            ],
            AppTextField(
              label: refusal ? l.problemRefuseReason : l.problemNoteLabel,
              hint: l.problemNoteHint,
              controller: _note,
              isRequired: refusal,
              minLines: _canClaim ? 2 : 3,
              maxLines: 5,
              maxLength: 1000,
              enabled: !_busy,
              textInputAction: TextInputAction.newline,
              keyboardType: TextInputType.multiline,
              textCapitalization: TextCapitalization.sentences,
            ),
            if (_canClaim) ...[
              const SizedBox(height: AppSpace.md),
              AppTextField(
                label: l.problemClaimLabel,
                helper: l.problemClaimHelp,
                controller: _claim,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                textInputAction: TextInputAction.done,
                unit: '€',
                enabled: !_busy,
              ),
            ],
            const SizedBox(height: AppSpace.md),
          ],
          if (widget.problems.photoKinds.contains(kind)) ...[
            Text(l.problemPhotoIntro, style: text.bodySmall),
            AppButton(
              label: _photo == null
                  ? l.disputeAddPhoto
                  : l.requestItemPhotoRemove,
              icon: _photo == null
                  ? Icons.add_a_photo_outlined
                  : Icons.delete_outline,
              variant: AppButtonVariant.tertiary,
              onPressed: _busy
                  ? null
                  : _photo == null
                  ? _pick
                  : () => setState(() {
                      _photo = null;
                      _error = null;
                    }),
            ),
            if (_photo != null)
              Text(l.problemPhotoReady, style: text.bodySmall),
            const SizedBox(height: AppSpace.md),
          ],
          if (kind != null && !attaching)
            InfoNotice(
              message: noShow
                  ? l.noShowNextBody
                  : refusal
                  ? l.problemRefuseNext
                  : l.problemNextBody,
              icon: Icons.info_outline_rounded,
            ),
        ],
      ),
    );
  }
}

class _KindRow extends StatelessWidget {
  const _KindRow({required this.kind, required this.onTap});

  final ProblemKind kind;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final l = L.of(context);
    final c = context.colors;
    final label = problemKindLabel(l, kind);

    return Semantics(
      button: true,
      label: label,
      onTap: onTap,
      child: ExcludeSemantics(
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(AppRadius.md),
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 52),
            child: Row(
              children: [
                Icon(_kindIcon(kind), color: c.textTertiary),
                const SizedBox(width: AppSpace.md),
                Expanded(
                  child: Text(
                    label,
                    style: Theme.of(context).textTheme.bodyLarge,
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
