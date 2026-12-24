/// "Change times": the traveler's new times on a live journey.
///
/// Two steps on one screen. First the times are edited leg by leg. Then the
/// review: the server previews what the change would do, naming every
/// affected parcel, which senders must agree and which are only told, and
/// whether it applies at once. Nothing is written until the traveler sends it.
/// Which parcels are affected and why is the server's answer; this screen
/// measures nothing.
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/app_state.dart';
import '../../core/api/api_exception.dart';
import '../../core/format/locale_formats.dart';
import '../../data/repositories.dart';
import '../../design/components/feedback.dart';
import '../../design/components/forms.dart';
import '../../design/components/navigation.dart';
import '../../design/components/primitives.dart';
import '../../design/components/route.dart';
import '../../design/components/status.dart';
import '../../design/layout/app_scaffold.dart';
import '../../design/tokens.dart';
import '../../domain/deal.dart' show DealCounterparty;
import '../../domain/journey.dart';
import '../../domain/progress.dart';
import '../../domain/schedule_change.dart';
import '../../l10n/app_localizations.dart';
import '../common/traveler_candidate_card.dart' show travelerInitial;
import 'journey_labels.dart';
import 'journey_route_steps.dart' show pickJourneyDateTime;
import 'progress_actions.dart' show progressStepLabel;
import 'schedule_change_widgets.dart';

class ChangeTimesScreen extends ConsumerStatefulWidget {
  const ChangeTimesScreen({required this.journeyId, super.key});

  final int journeyId;

  @override
  ConsumerState<ChangeTimesScreen> createState() => _ChangeTimesScreenState();
}

class _ChangeTimesScreenState extends ConsumerState<ChangeTimesScreen> {
  static const _reasonLimit = 500;

  final _reason = TextEditingController();
  final Map<int, DateTime> _depart = {};
  final Map<int, DateTime> _arrive = {};
  bool _seeded = false;
  bool _busy = false;
  String? _error;
  SchedulePreview? _preview;

  @override
  void dispose() {
    _reason.dispose();
    super.dispose();
  }

  /// Starts from the times in force. A time already reported as done goes back
  /// to them whenever it is learned, so a pick made before that is dropped.
  void _seed(Journey journey, JourneyProgress? progress) {
    for (final leg in journey.legs) {
      if (leg.departAt != null &&
          (!_seeded || _isDone(progress, leg, ProgressKind.departed))) {
        _depart[leg.id] = leg.departAt!;
      }
      if (leg.arriveAt != null &&
          (!_seeded || _isDone(progress, leg, ProgressKind.arrived))) {
        _arrive[leg.id] = leg.arriveAt!;
      }
    }
    _seeded = true;
  }

  /// The legs whose picked time differs from the one in force. Minutes, not
  /// seconds: a picker has no seconds, and a stored one must not read as an
  /// edit.
  List<LegTimesInput> _changed(Journey journey) {
    bool differs(DateTime? a, DateTime? b) =>
        a == null || b == null || a.difference(b).inMinutes != 0;
    return [
      for (final leg in journey.legs)
        if (_depart[leg.id] != null &&
            _arrive[leg.id] != null &&
            (differs(_depart[leg.id], leg.departAt) ||
                differs(_arrive[leg.id], leg.arriveAt)))
          LegTimesInput(
            legId: leg.id,
            departAt: _depart[leg.id]!,
            arriveAt: _arrive[leg.id]!,
          ),
    ];
  }

  Future<void> _pick(JourneyLeg leg, {required bool departure}) async {
    final map = departure ? _depart : _arrive;
    final picked = await pickJourneyDateTime(
      context,
      map[leg.id],
      zone: departure
          ? leg.originPlace?.timeZone
          : leg.destinationPlace?.timeZone,
    );
    if (picked == null || !mounted) return;
    setState(() {
      map[leg.id] = picked;
      _error = null;
    });
  }

  Future<void> _review(Journey journey) async {
    final l = L.of(context);
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final preview = await ref
          .read(journeyRepositoryProvider)
          .previewScheduleChange(journey.id, _changed(journey));
      if (!mounted) return;
      setState(() => _preview = preview);
    } on ApiException catch (error) {
      if (!mounted) return;
      setState(
        () => _error =
            scheduleFailureMessage(l, error) ??
            describeFailure(context, error).body,
      );
      // The trip may have moved on since the times were shown.
      ref.invalidate(journeyProgressProvider(journey.id));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _send(Journey journey) async {
    final l = L.of(context);
    final preview = _preview;
    if (preview == null) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final change = await ref
          .read(journeyRepositoryProvider)
          .proposeScheduleChange(
            journey.id,
            _changed(journey),
            reason: _reason.text,
          );
      if (!mounted) return;
      ref
        ..invalidate(journeyDetailProvider(journey.id))
        ..invalidate(journeyScheduleChangesProvider(journey.id))
        ..invalidate(journeyProgressProvider(journey.id))
        ..invalidate(myJourneysProvider);
      AppSnack.success(
        context,
        change != null && change.isWaiting
            ? l.scheduleSentToSenders(change.waitingFor)
            : l.scheduleApplied,
      );
      Navigator.of(context).pop();
    } on ApiException catch (error) {
      if (!mounted) return;
      // A refusal can mean the journey moved on: the review no longer holds,
      // so go back to the times with the sentence.
      setState(() {
        _preview = null;
        _error =
            scheduleFailureMessage(l, error) ??
            describeFailure(context, error).body;
      });
      ref.invalidate(journeyDetailProvider(journey.id));
      ref.invalidate(journeyScheduleChangesProvider(journey.id));
      ref.invalidate(journeyProgressProvider(journey.id));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = L.of(context);
    final journey = ref.watch(journeyDetailProvider(widget.journeyId));
    // What was reported decides which times are still open, so the form waits
    // for it. If it cannot be read, every time stays open and the server decides.
    final progress = ref.watch(journeyProgressProvider(widget.journeyId));
    final ready = progress.hasValue || progress.hasError;
    final data = ready ? journey.value : null;
    if (data != null) _seed(data, progress.value);
    final reviewing = _preview != null;

    return PopScope(
      canPop: !reviewing,
      onPopInvokedWithResult: (didPop, _) {
        // Back from the review returns to the times, not out of the screen.
        if (!didPop && reviewing) setState(() => _preview = null);
      },
      child: AppScaffold(
        topBar: AppTopBar(
          title: reviewing ? l.scheduleReviewTitle : l.scheduleChangeTitle,
          subtitle: reviewing ? null : l.scheduleChangeIntro,
          showBack: true,
          // The review opens with who has to say yes.
          showTitle: !reviewing,
        ),
        body: AsyncView<Journey>(
          value: ready ? journey : const AsyncLoading(),
          onRetry: () =>
              ref.invalidate(journeyDetailProvider(widget.journeyId)),
          loading: () => ListView(
            padding: AppScrollPadding.page(context),
            children: const [SkeletonDetail()],
          ),
          data: (j) => reviewing
              ? _Review(
                  journey: j,
                  preview: _preview!,
                  reason: _reason,
                  reasonLimit: _reasonLimit,
                  error: _error,
                  enabled: !_busy,
                )
              : _Edit(
                  journey: j,
                  progress: progress.value,
                  depart: _depart,
                  arrive: _arrive,
                  changedLegIds: {for (final leg in _changed(j)) leg.legId},
                  error: _error,
                  onPick: _pick,
                ),
        ),
        footer: data == null
            ? null
            : reviewing
            ? Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  AppButton(
                    label: _preview!.appliesAtOnce
                        ? l.scheduleApplyAction
                        : switch (_onlySender(ref, _preview!)) {
                            final sender? => l.scheduleAskName(sender.name),
                            _ => l.scheduleSendAction,
                          },
                    isLoading: _busy,
                    onPressed: () => _send(data),
                  ),
                  AppButton(
                    label: l.scheduleEditTimes,
                    variant: AppButtonVariant.tertiary,
                    onPressed: _busy
                        ? null
                        : () => setState(() => _preview = null),
                  ),
                ],
              )
            : AppButton(
                label: l.scheduleReviewAction,
                isLoading: _busy,
                onPressed: _changed(data).isEmpty ? null : () => _review(data),
              ),
      ),
    );
  }
}

ProgressReport? _report(
  JourneyProgress? progress,
  JourneyLeg leg,
  ProgressKind kind,
) => progress?.legs
    .where((row) => row.legId == leg.id)
    .firstOrNull
    ?.liveReport(kind);

/// The server keeps the departure of a leg reported departed, and both times
/// of a leg reported arrived.
bool _isDone(JourneyProgress? progress, JourneyLeg leg, ProgressKind kind) =>
    _report(progress, leg, kind) != null ||
    _report(progress, leg, ProgressKind.arrived) != null;

class _Edit extends StatelessWidget {
  const _Edit({
    required this.journey,
    required this.progress,
    required this.depart,
    required this.arrive,
    required this.changedLegIds,
    required this.error,
    required this.onPick,
  });

  final Journey journey;
  final JourneyProgress? progress;
  final Map<int, DateTime> depart;
  final Map<int, DateTime> arrive;
  final Set<int> changedLegIds;
  final String? error;
  final Future<void> Function(JourneyLeg leg, {required bool departure}) onPick;

  @override
  Widget build(BuildContext context) {
    final l = L.of(context);

    return ListView(
      padding: AppScrollPadding.pageWithFooter(context),
      children: [
        if (error != null) ...[
          InfoNotice(
            message: error!,
            tone: StatusTone.bad,
            icon: Icons.error_outline_rounded,
          ),
          const SizedBox(height: AppSpace.lg),
        ],
        for (final leg in journey.legs) ...[
          _LegEditor(
            leg: leg,
            progress: progress,
            depart: depart[leg.id],
            arrive: arrive[leg.id],
            changed: changedLegIds.contains(leg.id),
            onPickDepart: () => onPick(leg, departure: true),
            onPickArrive: () => onPick(leg, departure: false),
          ),
          const SizedBox(height: AppSpace.md),
        ],
        HintLine(text: l.scheduleStopsNote),
      ],
    );
  }
}

class _LegEditor extends StatelessWidget {
  const _LegEditor({
    required this.leg,
    required this.progress,
    required this.depart,
    required this.arrive,
    required this.changed,
    required this.onPickDepart,
    required this.onPickArrive,
  });

  final JourneyLeg leg;
  final JourneyProgress? progress;
  final DateTime? depart;
  final DateTime? arrive;
  final bool changed;
  final VoidCallback onPickDepart;
  final VoidCallback onPickArrive;

  @override
  Widget build(BuildContext context) {
    final l = L.of(context);
    final locale = Localizations.localeOf(context);
    final text = Theme.of(context).textTheme;
    final c = context.colors;

    Widget row(
      String label,
      DateTime? value,
      VoidCallback onPick, {
      required ProgressKind kind,
      String? zone,
    }) {
      final done = _isDone(progress, leg, kind);
      final onTap = done ? null : onPick;
      final shown = value == null
          ? '—'
          : LocaleFormats.dateTime(locale, value, zone: zone);
      return Semantics(
        button: !done,
        // The tick, in words.
        label: [
          label,
          if (_report(progress, leg, kind) != null)
            progressStepLabel(l, leg.mode, kind),
          shown,
        ].join(', '),
        onTap: onTap,
        child: ExcludeSemantics(
          child: InkWell(
            onTap: onTap,
            borderRadius: BorderRadius.circular(AppRadius.md),
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 52),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          label,
                          style: text.labelMedium?.copyWith(
                            color: c.textTertiary,
                          ),
                        ),
                        Text(shown, style: text.bodyLarge),
                      ],
                    ),
                  ),
                  Icon(
                    done ? Icons.check_rounded : Icons.edit_calendar_outlined,
                    color: c.textTertiary,
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    }

    return AppCard(
      accent: changed ? StatusTone.action : null,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          RouteSummary(
            from: legOriginLabel(leg),
            to: legDestinationLabel(leg),
            fromCountry: leg.originPlace?.countryCode,
            toCountry: leg.destinationPlace?.countryCode,
            style: text.titleSmall,
          ),
          const SizedBox(height: AppSpace.xs),
          row(
            l.scheduleDeparture,
            depart,
            onPickDepart,
            kind: ProgressKind.departed,
            zone: leg.originPlace?.timeZone,
          ),
          Divider(height: 1, color: c.hairline),
          row(
            l.scheduleArrival,
            arrive,
            onPickArrive,
            kind: ProgressKind.arrived,
            zone: leg.destinationPlace?.timeZone,
          ),
        ],
      ),
    );
  }
}

/// The one person who has to say yes, when it is one and the traveler's own
/// deliveries name them.
DealCounterparty? _onlySender(WidgetRef ref, SchedulePreview preview) {
  if (preview.mustAgree.length != 1) return null;
  final sender = affectedSender(ref, preview.mustAgree.single);
  return sender == null || sender.name.trim().isEmpty ? null : sender;
}

class _Review extends ConsumerWidget {
  const _Review({
    required this.journey,
    required this.preview,
    required this.reason,
    required this.reasonLimit,
    required this.error,
    required this.enabled,
  });

  final Journey journey;
  final SchedulePreview preview;
  final TextEditingController reason;
  final int reasonLimit;
  final String? error;
  final bool enabled;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = L.of(context);
    final c = context.colors;
    final text = Theme.of(context).textTheme;
    final mustAgree = preview.mustAgree;
    final told = preview.onlyTold;
    final sender = _onlySender(ref, preview);
    const gap = SizedBox(height: AppSpace.lg);

    return ListView(
      padding: AppScrollPadding.pageWithFooter(context, top: AppSpace.sm),
      children: [
        if (sender != null) ...[
          Center(
            child: AppAvatar(
              initials: travelerInitial(sender.name),
              name: sender.name,
              photo: sender.photo,
              size: 76,
            ),
          ),
          gap,
        ],
        Text(
          preview.appliesAtOnce
              ? l.scheduleAppliesAtOnceTitle
              : sender != null
              ? l.scheduleOneMustAgree(sender.name)
              : l.scheduleWaitsTitle(mustAgree.length),
          textAlign: TextAlign.center,
          style: text.headlineLarge,
        ),
        const SizedBox(height: AppSpace.xs),
        Text(
          preview.appliesAtOnce
              ? l.scheduleAppliesAtOnceBody
              : l.scheduleWaitsBody,
          textAlign: TextAlign.center,
          style: text.bodyLarge?.copyWith(color: c.textSecondary),
        ),
        const SizedBox(height: AppSpace.xxl),
        AppCard(
          child: LegChangeList(
            legs: preview.legs,
            journey: journey,
            departLabel: l.scheduleYouLeave,
            arriveLabel: l.scheduleYouArrive,
          ),
        ),
        // The server's own words, such as "Your ticket will be checked
        // again...", shown as sent.
        for (final notice in preview.notices) ...[
          const SizedBox(height: AppSpace.md),
          InfoNotice(
            message: notice.text,
            tone: StatusTone.action,
            icon: Icons.confirmation_number_outlined,
          ),
        ],
        if (error != null) ...[
          gap,
          InfoNotice(
            message: error!,
            tone: StatusTone.bad,
            icon: Icons.error_outline_rounded,
          ),
        ],
        if (mustAgree.isNotEmpty) ...[
          gap,
          AppTextField(
            label: sender == null
                ? l.scheduleReasonLabel
                : l.scheduleTellWhy(sender.name),
            hint: l.scheduleReasonHint,
            controller: reason,
            minLines: 1,
            maxLines: 4,
            maxLength: reasonLimit,
            enabled: enabled,
            keyboardType: TextInputType.multiline,
            textCapitalization: TextCapitalization.sentences,
          ),
          gap,
          InfoNotice(
            message: sender == null
                ? l.scheduleCancelCountsAny
                : l.scheduleCancelCounts(sender.name),
            tone: StatusTone.action,
            icon: Icons.info_outline_rounded,
          ),
        ],
        if (preview.parcels.isEmpty) ...[
          gap,
          HintLine(text: l.scheduleNoParcelsAffected),
        ],
        for (final (title, parcels) in [
          (l.scheduleMustAgreeTitle, mustAgree),
          (l.scheduleToldTitle, told),
        ])
          if (parcels.isNotEmpty) ...[
            SectionHeader(title: title),
            AppRowCard(
              children: [
                for (final parcel in parcels)
                  _AffectedRow(
                    parcel,
                    name: affectedParcelName(l, ref, parcel),
                  ),
              ],
            ),
          ],
      ],
    );
  }
}

/// One affected parcel: whose, why they are asked, and when it now arrives.
class _AffectedRow extends StatelessWidget {
  const _AffectedRow(this.parcel, {required this.name});

  final AffectedParcel parcel;
  final String name;

  @override
  Widget build(BuildContext context) {
    final l = L.of(context);
    final arrival = parcel.arrivalAfter;
    return AppRow(
      icon: Icons.inventory_2_outlined,
      title: name,
      subtitle: [
        if (parcel.trackingNumber case final number? when number != name)
          number,
        if (parcel.material)
          for (final reason in parcel.reasons) changeReasonText(l, reason),
        if (arrival != null)
          l.scheduleNewArrival(
            LocaleFormats.dateTime(
              Localizations.localeOf(context),
              arrival,
              zone: parcel.deliveryTimeZone,
            ),
          ),
      ].join('\n'),
    );
  }
}
