/// Problem reports on a delivery: the no-show action and banner, the list of
/// reports, and the one help sheet and report flow.
///
/// A report is a statement. It cancels nothing, refunds nothing and marks
/// nobody; the flow says so before it is sent and its confirmation says what
/// the server recorded. Which kinds can be reported, and whether the "did not
/// come" window is open, are the server's answers (`DealProblems`): there is
/// no clock and no status test on the phone.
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
import '../../design/components/navigation.dart';
import '../../design/components/primitives.dart';
import '../../design/components/sheets.dart';
import '../../design/components/status.dart';
import '../../design/layout/app_scaffold.dart';
import '../../design/tokens.dart';
import '../../domain/deal.dart';
import '../../domain/problems.dart';
import '../../domain/public_discovery.dart' show ListingTarget;
import '../../l10n/app_localizations.dart';
import '../common/listing_safety.dart';
import '../common/next_step.dart' show dealParcelName;
import '../deals/deal_parts.dart' show asSentence, otherPerson;
import '../deals/parcel_refusal.dart';
import '../support/support_widgets.dart';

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
    'problem_refusal_reason_invalid' => l.refuseParcelPickReason,
    'reason_required' => l.refuseParcelOtherNeedsNote,
    'problem_note_too_long' => l.problemErrorNoteTooLong,
    'not_a_party' => l.stateForbiddenBody,
    _ => null,
  };
}

const _handoverKinds = {
  ProblemKind.recipientUnavailable,
  ProblemKind.parcelMismatch,
};

const _parcelKinds = {
  ProblemKind.parcelDamaged,
  ProblemKind.parcelLost,
  ProblemKind.parcelStolen,
  ProblemKind.parcelSeized,
  ProblemKind.parcelDelayed,
  ProblemKind.notDelivered,
};

const _travelKinds = {ProblemKind.tripDisrupted, ProblemKind.customsDelay};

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
            deal: deal,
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
// The list of reports, and "Having a problem?"
// ---------------------------------------------------------------------------

/// Every report on the delivery. Hidden when there is none.
class ProblemsSection extends ConsumerWidget {
  const ProblemsSection({required this.dealId, super.key});

  final int dealId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final problems = ref.watch(dealProblemsProvider(dealId)).value;
    if (problems == null || problems.reports.isEmpty) {
      return const SizedBox.shrink();
    }

    final l = L.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpace.lg),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SectionHeader(title: l.problemsTitle),
          for (final report in problems.reports) ...[
            _ReportCard(report: report, problems: problems),
            const SizedBox(height: AppSpace.sm),
          ],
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
            if (report.kind == ProblemKind.pickupRefused &&
                report.status.isLive) ...[
              const SizedBox(height: AppSpace.md),
              AppButton(
                label: l.refusedSeeWhatHappensNext,
                icon: Icons.arrow_forward_rounded,
                variant: AppButtonVariant.secondary,
                onPressed: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) =>
                        ParcelRefusedScreen(dealId: problems.dealId),
                  ),
                ),
              ),
            ] else if (report.reportedByMe && report.hasPhoto) ...[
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

/// One "Something wrong?" entry per delivery: its pages, the code pages, the
/// dispute pages and the conversation all call [showDeliveryHelp].
class DeliveryHelpButton extends StatelessWidget {
  const DeliveryHelpButton({
    required this.deal,
    this.variant = AppButtonVariant.secondary,
    super.key,
  });

  final Deal deal;
  final AppButtonVariant variant;

  @override
  Widget build(BuildContext context) => AppButton(
    label: L.of(context).dealHavingProblem,
    icon: Icons.support_agent_rounded,
    variant: variant,
    onPressed: () => showDeliveryHelp(context, deal),
  );
}

/// The same entry in a page's top line: words when there is room for them,
/// the icon alone beside a title that has moved onto the line.
class DeliveryHelpLink extends StatelessWidget {
  const DeliveryHelpLink({required this.deal, this.tone, super.key});

  final Deal deal;

  /// The ink over a dark page.
  final Color? tone;

  @override
  Widget build(BuildContext context) {
    final l = L.of(context);
    void open() => showDeliveryHelp(context, deal);
    final roomy =
        MediaQuery.textScalerOf(context).scale(1) <= 1.2 &&
        MediaQuery.orientationOf(context) == Orientation.portrait &&
        MediaQuery.viewInsetsOf(context).bottom == 0;
    if (!roomy) {
      return AppIconButton(
        icon: Icons.support_agent_rounded,
        label: l.dealHavingProblem,
        tone: tone ?? context.colors.info,
        onPressed: open,
      );
    }
    return TextButton(
      style: TextButton.styleFrom(foregroundColor: tone ?? context.colors.info),
      onPressed: open,
      child: Text(l.dealHavingProblem),
    );
  }
}

/// What the help sheet was told to do after it closes.
sealed class _HelpResult {
  const _HelpResult();
}

class _HelpReport extends _HelpResult {
  const _HelpReport(this.problems, this.kind);
  final DealProblems problems;
  final ProblemKind kind;
}

class _HelpDispute extends _HelpResult {
  const _HelpDispute();
}

class _HelpCancel extends _HelpResult {
  const _HelpCancel();
}

class _HelpReportPerson extends _HelpResult {
  const _HelpReportPerson(this.target, this.name);
  final ListingTarget target;
  final String name;
}

class _HelpSupport extends _HelpResult {
  const _HelpSupport();
}

const _parcelOrder = [
  ProblemKind.parcelDelayed,
  ProblemKind.parcelDamaged,
  ProblemKind.parcelLost,
  ProblemKind.parcelStolen,
  ProblemKind.parcelSeized,
  ProblemKind.notDelivered,
];

/// Short words for the help and report pages; falls back to [problemKindLabel].
String _shortProblemLabel(L l, ProblemKind kind, String otherName) =>
    switch (kind) {
      ProblemKind.travelerNoShow || ProblemKind.senderUnavailable => asSentence(
        l.disputeReasonNoShow(otherName),
      ),
      ProblemKind.parcelDelayed => l.deliveryHelpLate,
      ProblemKind.parcelDamaged => l.disputeReasonDamaged,
      ProblemKind.parcelLost => l.deliveryHelpLost,
      ProblemKind.other => l.problemKindOther,
      _ => problemKindLabel(l, kind),
    };

/// The delivery's contextual problem page. Asks what happened mapped onto the
/// existing server kinds and flows, and shows only what the server allows this
/// viewer at this stage.
Future<void> showDeliveryHelp(BuildContext context, Deal deal) async {
  final result = await Navigator.of(context).push<_HelpResult>(
    MaterialPageRoute<_HelpResult>(
      builder: (_) => _DeliveryHelpPage(deal: deal),
    ),
  );
  if (result == null || !context.mounted) return;
  switch (result) {
    case _HelpReport(:final problems, :final kind):
      if (kind == ProblemKind.pickupRefused) {
        await Navigator.of(context).push(
          MaterialPageRoute<void>(
            builder: (_) => RefuseParcelScreen(dealId: deal.id),
          ),
        );
      } else {
        await showProblemSheet(
          context,
          problems: problems,
          fixedKind: kind,
          deal: deal,
        );
      }
    case _HelpDispute():
      context.openDisputeForm(deal.id);
    case _HelpCancel():
      context.openCancel(deal.id);
    case _HelpReportPerson(:final target, :final name):
      final repository = ProviderScope.containerOf(
        context,
        listen: false,
      ).read(listingSafetyRepositoryProvider);
      await showListingReportSheet(
        context,
        target: target,
        name: name,
        repository: repository,
      );
    case _HelpSupport():
      context.openSupport(dealId: deal.id);
  }
}

class _DeliveryHelpPage extends ConsumerWidget {
  const _DeliveryHelpPage({required this.deal});

  final Deal deal;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = L.of(context);
    final c = context.colors;
    final accountId = ref.watch(accountProvider.select((a) => a?.id));
    final sending = accountId == null || deal.isSender(accountId);
    final other = otherPerson(l, deal, isSender: sending);
    final problemsAsync = ref.watch(dealProblemsProvider(deal.id));
    final problems = problemsAsync.value;

    Widget reportRow(ProblemKind kind) => AppRow(
      key: ValueKey('help-kind-${kind.wire}'),
      icon: _kindIcon(kind),
      title: _shortProblemLabel(l, kind, other),
      onTap: problems == null
          ? null
          : () => Navigator.of(context).pop(_HelpReport(problems, kind)),
    );

    final reportRows = <Widget>[
      if (problems != null && problems.canReportNoShow)
        reportRow(problems.noShowKind),
      if (problems != null &&
          problems.reportableKinds.contains(ProblemKind.pickupRefused))
        reportRow(ProblemKind.pickupRefused),
      if (problems != null)
        for (final kind in problems.generalKinds)
          if (_handoverKinds.contains(kind)) reportRow(kind),
      if (problems != null)
        for (final kind in _parcelOrder)
          if (problems.generalKinds.contains(kind)) reportRow(kind),
      if (problems != null)
        for (final kind in problems.generalKinds)
          if (_parcelKinds.contains(kind) && !_parcelOrder.contains(kind))
            reportRow(kind),
      if (problems != null)
        for (final kind in problems.generalKinds)
          if (_travelKinds.contains(kind)) reportRow(kind),
      if (problems != null && problems.generalKinds.contains(ProblemKind.other))
        reportRow(ProblemKind.other),
    ];

    final moneyRows = <Widget>[
      if (deal.availableActions.contains('open_dispute'))
        AppRow(
          key: const ValueKey('help-dispute'),
          icon: Icons.gavel_rounded,
          title: l.dealActionDispute,
          subtitle: l.deliveryHelpDisputeSubtitle,
          onTap: () => Navigator.of(context).pop(const _HelpDispute()),
        ),
      if (deal.cancellation?.allowed ?? false)
        AppRow(
          key: const ValueKey('help-cancel'),
          leading: Icon(
            Icons.cancel_outlined,
            size: AppIconSize.large,
            color: c.danger,
          ),
          title: l.refusedCancelDelivery,
          subtitle: sending ? l.deliveryHelpCancelSubtitle : null,
          onTap: () => Navigator.of(context).pop(const _HelpCancel()),
        ),
    ];

    final profileId = deal.counterparty?.publicProfileId;
    final contactRows = <Widget>[
      AppRow(
        key: const ValueKey('help-support'),
        leading: const SupportAvatar(size: 40),
        title: l.supportWriteTitle,
        subtitle: l.supportDeliveryAttached,
        onTap: () => Navigator.of(context).pop(const _HelpSupport()),
      ),
      if (profileId != null && profileId.isNotEmpty)
        AppRow(
          key: const ValueKey('help-report-person'),
          icon: Icons.flag_outlined,
          title: l.deliveryHelpReportPersonNamed(other),
          subtitle: l.deliveryHelpReportPersonSubtitle,
          onTap: () => Navigator.of(context).pop(
            _HelpReportPerson(
              ListingTarget.profile(profileId),
              deal.counterparty?.name ?? '',
            ),
          ),
        ),
    ];

    final hasNoOptions =
        reportRows.isEmpty &&
        moneyRows.isEmpty &&
        (profileId == null || profileId.isEmpty);

    return AppScaffold(
      topBar: AppTopBar(
        title: l.dealHavingProblem,
        subtitle: l.disputeAbout(dealParcelName(l, deal), other),
        showBack: true,
      ),
      body: SingleChildScrollView(
        padding: AppScrollPadding.page(context, top: AppSpace.xs),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (problemsAsync.hasError && problems == null) ...[
              InfoNotice(
                message: l.problemErrorNotAllowed,
                tone: StatusTone.waiting,
                icon: Icons.sync_problem_rounded,
              ),
              const SizedBox(height: AppSpace.md),
            ],
            if (hasNoOptions) ...[
              Text(
                l.deliveryHelpNothing,
                style: Theme.of(
                  context,
                ).textTheme.bodyMedium?.copyWith(color: c.textSecondary),
              ),
              const SizedBox(height: AppSpace.md),
            ],
            if (reportRows.isNotEmpty) ...[
              AppRowCard(children: reportRows),
              const SizedBox(height: AppSpace.md),
            ],
            if (moneyRows.isNotEmpty) ...[
              AppRowCard(children: moneyRows),
              const SizedBox(height: AppSpace.md),
            ],
            AppRowCard(children: contactRows),
          ],
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// The report flow
// ---------------------------------------------------------------------------

Future<void> showProblemSheet(
  BuildContext context, {
  required DealProblems problems,
  ProblemKind? fixedKind,
  ShipmentProblem? existing,
  Deal? deal,
}) => Navigator.of(context).push<void>(
  MaterialPageRoute<void>(
    builder: (_) => _ProblemPage(
      problems: problems,
      fixedKind: fixedKind,
      existing: existing,
      deal: deal,
    ),
  ),
);

class _ProblemPage extends ConsumerStatefulWidget {
  const _ProblemPage({
    required this.problems,
    this.fixedKind,
    this.existing,
    this.deal,
  });

  final DealProblems problems;
  final ProblemKind? fixedKind;
  final ShipmentProblem? existing;
  final Deal? deal;

  @override
  ConsumerState<_ProblemPage> createState() => _ProblemPageState();
}

class _ProblemPageState extends ConsumerState<_ProblemPage> {
  final _note = TextEditingController();
  final _claim = TextEditingController();
  late final AccountSession? _session;
  late ShipmentProblem? _saved = widget.existing;
  late bool _useFixedKind = widget.fixedKind != null;
  ProblemKind? _kind;
  ({Uint8List bytes, String type})? _photo;
  bool _busy = false;
  bool _done = false;
  String? _error;

  ProblemKind? get _chosen =>
      _saved?.kind ?? (_useFixedKind ? widget.fixedKind : _kind);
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
          ..invalidate(dealDetailProvider(dealId))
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
      setState(() => _done = true);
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

  Widget _photoRow(L l) => AppRowCard(
    children: [
      AppRow(
        icon: _photo == null
            ? Icons.add_a_photo_outlined
            : Icons.delete_outline_rounded,
        title: _photo == null ? l.disputeAddPhoto : l.requestItemPhotoRemove,
        subtitle: _photo == null
            ? l.problemPhotoOnlyStaff
            : l.problemPhotoReady,
        onTap: _busy
            ? null
            : _photo == null
            ? _pick
            : () => setState(() {
                _photo = null;
                _error = null;
              }),
      ),
    ],
  );

  @override
  Widget build(BuildContext context) {
    // Keep the provider listened on the active route so invalidating it after
    // a refusal re-fetches right away rather than waiting for pop.
    ref.watch(dealProblemsProvider(widget.problems.dealId));
    final l = L.of(context);
    final text = Theme.of(context).textTheme;
    final kind = _chosen;
    final noShow = kind?.isNoShow ?? false;
    final attaching = _saved != null && !_done;
    final confirming = _done && _saved != null;
    final deal = widget.deal;
    final accountId = ref.watch(accountProvider.select((a) => a?.id));
    final sending =
        deal == null || accountId == null || deal.isSender(accountId);
    final other = deal == null
        ? (sending ? l.dealTheTraveler : l.dealTheSender)
        : otherPerson(l, deal, isSender: sending);
    final dealLine = deal == null
        ? null
        : l.disputeAbout(dealParcelName(l, deal), other);

    if (confirming) {
      final report = _saved!;
      final status = _statusCopy(l, report.status);
      return AppScaffold(
        topBar: AppTopBar(
          title: l.problemReportedTitle,
          subtitle: problemKindLabel(l, report.kind),
          showBack: true,
        ),
        footer: AppButton(
          label: l.problemBackToDelivery,
          onPressed: () => Navigator.of(context).pop(),
        ),
        body: ListView(
          padding: AppScrollPadding.pageWithFooter(context, top: AppSpace.xs),
          children: [
            AppCard(
              accent: status.tone,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(l.problemReportedBody, style: text.titleMedium),
                  const SizedBox(height: AppSpace.md),
                  Row(
                    children: [
                      Text(
                        '${l.problemStatusLabel}: ',
                        style: text.bodySmall?.copyWith(
                          color: context.colors.textSecondary,
                        ),
                      ),
                      Flexible(
                        child: StatusPill(
                          label: status.label,
                          tone: status.tone,
                          icon: status.icon,
                          compact: true,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: AppSpace.sm),
                  Text(
                    l.problemConfirmationNote,
                    style: text.bodySmall?.copyWith(
                      color: context.colors.textSecondary,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      );
    }

    final title = attaching
        ? l.problemPhotoReadyTitle
        : kind == null
        ? l.problemSheetTitle
        : _shortProblemLabel(l, kind, other);
    final subtitle = attaching
        ? problemKindLabel(l, kind!)
        : dealLine ??
              (noShow
                  ? l.noShowSheetIntro
                  : kind == null
                  ? l.problemSheetIntro
                  : null);
    final canSend = attaching ? _photo != null : kind != null;
    final canEditKind = !attaching && widget.existing == null && kind != null;
    final canDispute = deal?.availableActions.contains('open_dispute') ?? false;

    return DismissKeyboardOnTap(
      child: AppScaffold(
        topBar: AppTopBar(
          title: title,
          subtitle: subtitle,
          showBack: true,
          actions: [
            if (canEditKind)
              AppIconButton(
                label: l.actionEdit,
                icon: Icons.edit_outlined,
                onPressed: _busy
                    ? null
                    : () => setState(() {
                        _useFixedKind = false;
                        _kind = null;
                        _claim.clear();
                        _photo = null;
                        _error = null;
                      }),
              ),
          ],
        ),
        footer: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (_error != null) ...[
              Semantics(
                liveRegion: true,
                child: Text(
                  _error!,
                  style: text.bodyMedium?.copyWith(
                    color: context.colors.danger,
                  ),
                ),
              ),
              const SizedBox(height: AppSpace.md),
            ],
            AppButton(
              label: attaching
                  ? l.problemSendPhoto
                  : noShow
                  ? l.noShowSendAction
                  : l.problemSendAction,
              isLoading: _busy,
              onPressed: canSend ? _send : null,
            ),
            if (attaching) ...[
              const SizedBox(height: AppSpace.xs),
              AppButton(
                label: l.problemBackToDelivery,
                variant: AppButtonVariant.tertiary,
                onPressed: _busy ? null : () => Navigator.of(context).pop(),
              ),
            ],
          ],
        ),
        body: ListView(
          padding: AppScrollPadding.pageWithFooter(context, top: AppSpace.xs),
          children: [
            if (kind == null)
              AppRowCard(
                children: [
                  for (final option in widget.problems.generalKinds)
                    AppRow(
                      icon: _kindIcon(option),
                      title: _shortProblemLabel(l, option, other),
                      onTap: () => setState(() => _kind = option),
                    ),
                ],
              ),
            if (attaching) ...[
              if (widget.problems.photoKinds.contains(kind)) ...[
                _photoRow(l),
                const SizedBox(height: AppSpace.md),
                HintLine(text: l.problemPhotoIntro),
              ],
            ] else if (kind != null) ...[
              if (noShow && dealLine != null) ...[
                HintLine(text: l.noShowSheetIntro),
                const SizedBox(height: AppSpace.md),
              ],
              AppTextField(
                label: l.disputeDescription,
                labelInside: true,
                hint: l.problemNoteHint,
                controller: _note,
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
              if (widget.problems.photoKinds.contains(kind)) ...[
                const SizedBox(height: AppSpace.md),
                _photoRow(l),
              ],
              const SizedBox(height: AppSpace.md),
              HintLine(
                text: noShow
                    ? l.noShowNextBody
                    : canDispute
                    ? l.problemDoesNotStopMoney
                    : l.problemNextBody,
              ),
            ],
          ],
        ),
      ),
    );
  }
}
