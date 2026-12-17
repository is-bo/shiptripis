/// The trip-progress controls: the stepper on a journey, the question card on
/// Home, the sheet a reminder opens and the "running late" sheet.
///
/// What a report is, and is not: a statement the traveler makes about a leg.
/// Senders read it marked "confirmed by the traveler". Nothing here decides
/// order or time. The server names the question to ask and lists the steps it
/// will accept; this file draws exactly those, and the wording it uses is
/// shared with the sender's tracking card.
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/app_state.dart';
import '../../app/router.dart';
import '../../core/time/place_clock.dart';
import '../../data/repositories.dart';
import '../../design/components/feedback.dart';
import '../../design/components/primitives.dart';
import '../../design/components/sheets.dart';
import '../../design/components/status.dart';
import '../../design/components/timeline.dart';
import '../../design/tokens.dart';
import '../../domain/progress.dart';
import '../../l10n/app_localizations.dart';
import 'progress_actions.dart';

/// The zone and the city a step is about: the origin for a departure (and for
/// "at the port"), the destination for an arrival.
(String?, String) _stepPlace(LegProgress leg, ProgressKind kind) =>
    kind == ProgressKind.arrived
    ? (leg.destinationTimeZone, leg.destinationName)
    : (leg.originTimeZone, leg.originName);

String _stepClock(
  L l,
  Locale locale,
  DateTime when,
  LegProgress leg,
  ProgressKind kind,
) {
  final (zone, city) = _stepPlace(leg, kind);
  return progressClockTime(l, locale, when, zone: zone, city: city);
}

/// The Home card's glyph: the mode, and for a flight whose kind it can show
/// the difference between taking off and landing.
IconData _questionIcon(TransportMode mode, ProgressKind kind) {
  if (kind == ProgressKind.arrived && mode == TransportMode.flight) {
    return Icons.flight_land_rounded;
  }
  return switch (mode) {
    TransportMode.flight => Icons.flight_takeoff_rounded,
    TransportMode.drive => Icons.directions_car_filled_rounded,
    TransportMode.sea => Icons.directions_boat_filled_rounded,
    TransportMode.unknown => Icons.flag_outlined,
  };
}

IconData _stepIcon(TransportMode mode, ProgressKind kind) {
  if (kind == ProgressKind.atPort) return Icons.directions_boat_filled_rounded;
  return _questionIcon(mode, kind);
}

// ---------------------------------------------------------------------------
// The stepper on the journey
// ---------------------------------------------------------------------------

/// "Trip progress": one step per leg with its event lines, one large button
/// for the step to answer, the "running late" sheet, and an undo for the last
/// update while the server still allows it.
class JourneyProgressSection extends ConsumerStatefulWidget {
  const JourneyProgressSection({
    required this.journeyId,
    this.inCareCount,
    super.key,
  });

  final int journeyId;

  /// Parcels in the traveler's care, shown once the last leg has arrived.
  final int? inCareCount;

  @override
  ConsumerState<JourneyProgressSection> createState() =>
      _JourneyProgressSectionState();
}

class _JourneyProgressSectionState
    extends ConsumerState<JourneyProgressSection> {
  bool _busy = false;
  String? _error;

  Future<void> _run(Future<String?> Function() action, String? success) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    final failure = await action();
    if (!mounted) return;
    setState(() {
      _busy = false;
      _error = failure;
    });
    if (failure == null && success != null) AppSnack.success(context, success);
  }

  @override
  Widget build(BuildContext context) {
    final l = L.of(context);
    final progress = ref.watch(journeyProgressProvider(widget.journeyId));

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SectionHeader(title: l.progressTitle, subtitle: l.progressIntro),
        AsyncView<JourneyProgress>(
          value: progress,
          onRetry: () =>
              ref.invalidate(journeyProgressProvider(widget.journeyId)),
          loading: () => const SkeletonCardList(count: 1),
          error: (error) => InlineFailure(
            error: error,
            onRetry: () =>
                ref.invalidate(journeyProgressProvider(widget.journeyId)),
          ),
          data: (data) => _content(context, data),
        ),
      ],
    );
  }

  Widget _content(BuildContext context, JourneyProgress data) {
    final l = L.of(context);
    final locale = Localizations.localeOf(context);
    if (data.legs.isEmpty) return const SizedBox.shrink();

    final now = data.serverTime ?? DateTime.now();

    // The current leg is the first one that has not arrived. The server's
    // question and action list say what can be reported.
    final currentIndex = data.legs.indexWhere((leg) => !leg.isFinished);
    final current = currentIndex < 0 ? null : data.legs[currentIndex];

    final question = data.currentQuestion;
    LegProgress? questionLeg;
    if (question != null) {
      for (final leg in data.legs) {
        if (leg.legId == question.legId) questionLeg = leg;
      }
    }

    // Undo belongs to the most recent live update that can still be taken
    // back, whichever leg it was on.
    ProgressReport? undoable;
    LegProgress? undoableLeg;
    for (final leg in data.legs) {
      for (final report in leg.liveReports) {
        if (report.canRetract &&
            (undoable == null ||
                report.reportedAt.isAfter(undoable.reportedAt))) {
          undoable = report;
          undoableLeg = leg;
        }
      }
    }

    // Which step the one large button answers: the question the server asks
    // now, otherwise the first step the server accepts now, otherwise the
    // first step it will accept later (shown disabled, with when).
    ProgressKind? stepKind;
    LegProgress? stepLeg;
    var canReport = false;
    DateTime? availableAt;
    if (question != null && questionLeg != null) {
      stepKind = question.kind;
      stepLeg = questionLeg;
      canReport = true;
    } else if (current != null) {
      final action =
          current.nextActions.where((a) => a.canReportNow).firstOrNull ??
          current.primaryAction;
      if (action != null) {
        stepKind = action.kind;
        stepLeg = current;
        canReport = action.canReportNow;
        availableAt = action.availableAt;
      }
    }

    // A new expected time is offered exactly when the server allows one: the
    // departure before the leg leaves, the arrival after.
    final canEstimate =
        current != null &&
        (current.hasDeparted
            ? current.canEstimateArrival
            : current.canEstimateDeparture);

    final steps = [
      for (final (index, leg) in data.legs.indexed)
        LifecycleStep(
          label: l.proofLegLabel(
            leg.position + 1,
            leg.originName,
            leg.destinationName,
          ),
          state: leg.isFinished
              ? LifecycleState.done
              : index == currentIndex
              ? LifecycleState.waitingOnYou
              : LifecycleState.upcoming,
          notes: trackingEventNotes(
            l,
            locale,
            leg.events,
            mode: leg.mode,
            now: now,
            byYou: true,
            originTimeZone: leg.originTimeZone,
            destinationTimeZone: leg.destinationTimeZone,
          ),
        ),
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        LifecycleTimeline(steps: steps),
        if (stepKind != null && stepLeg != null) ...[
          const SizedBox(height: AppSpace.sm),
          AppButton(
            label: progressYesLabel(l, stepLeg.mode, stepKind),
            icon: _stepIcon(stepLeg.mode, stepKind),
            isLoading: _busy,
            onPressed: canReport
                ? () => _run(
                    () => sendProgress(
                      ref,
                      context,
                      journeyId: widget.journeyId,
                      legId: stepLeg!.legId,
                      kind: stepKind!,
                    ),
                    l.progressSent,
                  )
                : null,
          ),
          if (question != null && questionLeg != null && question.isSnoozed)
            Padding(
              padding: const EdgeInsets.only(top: AppSpace.xs),
              child: Text(
                l.progressSnoozedUntil(
                  _stepClock(
                    l,
                    locale,
                    question.snoozedUntil!,
                    questionLeg,
                    question.kind,
                  ),
                ),
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: context.colors.textTertiary,
                ),
              ),
            ),
          const SizedBox(height: AppSpace.sm),
          // A disabled button always says what would enable it.
          Text(
            !canReport && availableAt != null
                ? l.progressAvailableFrom(
                    progressClockTime(
                      l,
                      locale,
                      availableAt,
                      zone: _stepPlace(stepLeg, stepKind).$1,
                      city: _stepPlace(stepLeg, stepKind).$2,
                    ),
                  )
                : l.progressNeedsNetwork,
            style: Theme.of(
              context,
            ).textTheme.bodySmall?.copyWith(color: context.colors.textTertiary),
          ),
        ],
        // A new expected time stands on its own: the server may allow one
        // while no step is due to be reported.
        if (canEstimate) ...[
          const SizedBox(height: AppSpace.sm),
          AppButton(
            label: l.progressRunningLate,
            icon: Icons.schedule_rounded,
            variant: AppButtonVariant.secondary,
            onPressed: _busy
                ? null
                : () => showDelaySheet(
                    context,
                    journeyId: widget.journeyId,
                    leg: current,
                    serverTime: data.serverTime,
                  ),
          ),
        ],
        if (data.legs.isNotEmpty &&
            data.legs.every((leg) => leg.isFinished) &&
            widget.inCareCount != null) ...[
          const SizedBox(height: AppSpace.md),
          InfoNotice(
            message: l.tripProgressInCare(widget.inCareCount!),
            tone: StatusTone.progress,
            icon: Icons.luggage_outlined,
          ),
        ],
        if (_error != null) ...[
          const SizedBox(height: AppSpace.md),
          InfoNotice(
            message: _error!,
            tone: StatusTone.bad,
            icon: Icons.error_outline_rounded,
          ),
        ],
        if (undoable != null && undoableLeg != null) ...[
          const SizedBox(height: AppSpace.md),
          _UndoRow(
            label: progressStepLabel(l, undoableLeg.mode, undoable.kind),
            busy: _busy,
            onUndo: () => _run(
              () => undoProgress(
                ref,
                context,
                journeyId: widget.journeyId,
                progressId: undoable!.id,
              ),
              l.progressUndone,
            ),
          ),
        ],
      ],
    );
  }
}

class _UndoRow extends StatelessWidget {
  const _UndoRow({
    required this.label,
    required this.busy,
    required this.onUndo,
  });

  final String label;
  final bool busy;
  final VoidCallback onUndo;

  @override
  Widget build(BuildContext context) {
    final l = L.of(context);
    return AppInsetGroup(
      child: Row(
        children: [
          Expanded(
            child: Text(
              '$label\n${l.progressUndoHint}',
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                color: context.colors.textSecondary,
              ),
            ),
          ),
          const SizedBox(width: AppSpace.md),
          AppButton(
            label: l.progressUndo,
            variant: AppButtonVariant.tertiary,
            expand: false,
            onPressed: busy ? null : onUndo,
          ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// The question
// ---------------------------------------------------------------------------

/// "Have you boarded your flight from {place}?" with "Yes", "I'm running
/// late" and "Ask me later".
///
/// One piece of UI for Home (a card) and for the reminder (a sheet), so both
/// answer the same way. "Ask me later" asks the server to stop reminding for a
/// while; the server says when it will ask again.
class ProgressQuestion extends ConsumerStatefulWidget {
  const ProgressQuestion({
    required this.journeyId,
    required this.legId,
    required this.kind,
    required this.mode,
    required this.place,
    required this.onClose,
    this.zone,
    this.scheduledAt,
    this.expectedAt,
    this.leg,
    this.serverTime,
    this.showBody = false,
    super.key,
  });

  final int journeyId;
  final int legId;
  final ProgressKind kind;
  final TransportMode mode;
  final String place;

  /// The city's zone; without it the time is read on the phone's clock.
  final String? zone;

  /// The time the question is about: the traveler's estimate when there is
  /// one, the planned time otherwise.
  final DateTime? scheduledAt;
  final DateTime? expectedAt;

  /// The leg itself, when the caller already holds the progress view. Home
  /// does not, and fetches it only when "I'm running late" is tapped.
  final LegProgress? leg;
  final DateTime? serverTime;

  /// Called after a report, a snooze, or a dismissal.
  final VoidCallback onClose;

  /// The sheet explains who sees the answer; the Home card is already terse.
  final bool showBody;

  @override
  ConsumerState<ProgressQuestion> createState() => _ProgressQuestionState();
}

class _ProgressQuestionState extends ConsumerState<ProgressQuestion> {
  bool _busy = false;
  String? _error;

  Future<void> _yes() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    final failure = await sendProgress(
      ref,
      context,
      journeyId: widget.journeyId,
      legId: widget.legId,
      kind: widget.kind,
    );
    if (!mounted) return;
    if (failure == null) {
      widget.onClose();
      return;
    }
    setState(() {
      _busy = false;
      _error = failure;
    });
  }

  Future<void> _askLater() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    final (failure, progress) = await snoozeQuestion(
      ref,
      context,
      journeyId: widget.journeyId,
      legId: widget.legId,
      kind: widget.kind,
    );
    if (!mounted) return;
    if (failure == null) {
      final l = L.of(context);
      final snoozedUntil = progress?.currentQuestion?.snoozedUntil;
      if (snoozedUntil != null) {
        AppSnack.success(
          context,
          l.progressSnoozedUntil(
            progressClockTime(
              l,
              Localizations.localeOf(context),
              snoozedUntil,
              zone: widget.zone,
              city: widget.place,
            ),
          ),
        );
      }
      widget.onClose();
      return;
    }
    setState(() {
      _busy = false;
      _error = failure;
    });
  }

  /// The sheet needs the whole leg to offer new times. The journey screen and
  /// the reminder already hold it; Home reads it only now.
  Future<void> _runningLate() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final progress = widget.leg != null
          ? null
          : await ref
                .read(journeyRepositoryProvider)
                .progress(widget.journeyId);
      if (!mounted) return;
      LegProgress? leg = widget.leg;
      if (leg == null) {
        for (final candidate in progress?.legs ?? const <LegProgress>[]) {
          if (candidate.legId == widget.legId) leg = candidate;
        }
      }
      setState(() => _busy = false);
      if (leg == null) return;
      await showDelaySheet(
        context,
        journeyId: widget.journeyId,
        leg: leg,
        serverTime: progress?.serverTime ?? widget.serverTime,
      );
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = describeFailure(context, error).body;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = L.of(context);
    final locale = Localizations.localeOf(context);
    final text = Theme.of(context).textTheme;
    final c = context.colors;
    final timeLine = progressQuestionTimeLine(
      l,
      locale,
      scheduledAt: widget.scheduledAt,
      expectedAt: widget.expectedAt,
      zone: widget.zone,
      city: widget.place,
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          progressQuestionLabel(l, widget.mode, widget.kind, widget.place),
          style: text.titleSmall,
        ),
        if (timeLine.isNotEmpty) ...[
          const SizedBox(height: AppSpace.xs),
          Text(
            timeLine,
            style: text.bodySmall?.copyWith(color: c.textSecondary),
          ),
        ],
        if (widget.showBody) ...[
          const SizedBox(height: AppSpace.xs),
          Text(
            l.progressQuestionNote,
            style: text.bodyMedium?.copyWith(color: c.textSecondary),
          ),
        ],
        if (_error != null) ...[
          const SizedBox(height: AppSpace.md),
          InfoNotice(
            message: _error!,
            tone: StatusTone.bad,
            icon: Icons.error_outline_rounded,
          ),
        ],
        const SizedBox(height: AppSpace.lg),
        AppButton(
          label: progressYesLabel(l, widget.mode, widget.kind),
          isLoading: _busy,
          onPressed: _yes,
        ),
        const SizedBox(height: AppSpace.sm),
        AppButton(
          label: l.progressRunningLate,
          icon: Icons.schedule_rounded,
          variant: AppButtonVariant.secondary,
          onPressed: _busy ? null : _runningLate,
        ),
        const SizedBox(height: AppSpace.sm),
        AppButton(
          label: l.progressAskLater,
          variant: AppButtonVariant.tertiary,
          onPressed: _busy ? null : _askLater,
        ),
        const SizedBox(height: AppSpace.xs),
        Text(
          l.progressNeedsNetwork,
          style: text.bodySmall?.copyWith(color: c.textTertiary),
        ),
      ],
    );
  }
}

/// The reminder's destination: the same question, as a sheet.
Future<void> showProgressQuestionSheet(
  BuildContext context, {
  required int journeyId,
  required int legId,
  required ProgressKind kind,
  required TransportMode mode,
  required String place,
  String? zone,
  DateTime? scheduledAt,
  DateTime? expectedAt,
  LegProgress? leg,
  DateTime? serverTime,
}) => showAppSheet<void>(
  context,
  builder: (sheetContext) => AppSheet(
    title: L.of(sheetContext).progressTitle,
    child: ProgressQuestion(
      journeyId: journeyId,
      legId: legId,
      kind: kind,
      mode: mode,
      place: place,
      zone: zone,
      scheduledAt: scheduledAt,
      expectedAt: expectedAt,
      leg: leg,
      serverTime: serverTime,
      showBody: true,
      onClose: () => Navigator.of(sheetContext).maybePop(),
    ),
  ),
);

/// The Home "needs attention" card.
class ProgressQuestionCard extends ConsumerWidget {
  const ProgressQuestionCard({required this.question, super.key});

  final PendingProgressQuestion question;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return AppCard(
      accent: StatusTone.action,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: AppSpace.xs),
            child: Icon(
              _questionIcon(question.mode, question.kind),
              size: AppIconSize.medium,
              color: context.colors.attention,
            ),
          ),
          const SizedBox(width: AppSpace.md),
          Expanded(
            child: ProgressQuestion(
              journeyId: question.journeyId,
              legId: question.legId,
              kind: question.kind,
              mode: question.mode,
              place: question.placeName,
              zone: question.timeZone,
              scheduledAt: question.plannedAt,
              expectedAt: question.expectedAt,
              // The question disappears by itself once the server's list
              // refreshes; nothing to close on Home.
              onClose: () {},
            ),
          ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// The delay sheet
// ---------------------------------------------------------------------------

/// Opens "Running late?": the traveler's new expected time for one leg.
Future<void> showDelaySheet(
  BuildContext context, {
  required int journeyId,
  required LegProgress leg,
  DateTime? serverTime,
}) => showAppSheet<void>(
  context,
  builder: (_) =>
      _DelaySheet(journeyId: journeyId, leg: leg, serverTime: serverTime),
);

class _DelaySheet extends ConsumerStatefulWidget {
  const _DelaySheet({
    required this.journeyId,
    required this.leg,
    this.serverTime,
  });

  final int journeyId;
  final LegProgress leg;
  final DateTime? serverTime;

  @override
  ConsumerState<_DelaySheet> createState() => _DelaySheetState();
}

class _DelaySheetState extends ConsumerState<_DelaySheet> {
  late final bool _departure = !widget.leg.hasDeparted;

  DateTime? _chosen;
  bool _busy = false;
  String? _error;
  bool _tooLate = false;

  DateTime get _now => widget.serverTime ?? DateTime.now();

  String? get _zone =>
      _departure ? widget.leg.originTimeZone : widget.leg.destinationTimeZone;

  String get _city =>
      _departure ? widget.leg.originName : widget.leg.destinationName;

  /// The current expected-or-planned instant for the step being changed.
  DateTime? get _planned => _departure
      ? widget.leg.expectedDepartAt ?? widget.leg.scheduledDepartAt
      : widget.leg.expectedArriveAt ?? widget.leg.scheduledArriveAt;

  /// The later of the current time and the server's clock rounded up to five
  /// minutes, so a quick choice is never in the past.
  DateTime get _base {
    final wall = _now;
    final rounded = DateTime(
      wall.year,
      wall.month,
      wall.day,
      wall.hour,
      wall.minute,
    ).add(Duration(minutes: (5 - wall.minute % 5) % 5));
    final planned = _planned;
    if (planned == null) return rounded;
    return planned.isAfter(rounded) ? planned : rounded;
  }

  String _clock(DateTime when) => progressClockTime(
    L.of(context),
    Localizations.localeOf(context),
    when,
    zone: _zone,
    city: _city,
  );

  String _question(L l) => _departure
      ? switch (widget.leg.mode) {
          TransportMode.flight => l.progressDelayQuestionBoard,
          _ => l.progressDelayQuestionLeave,
        }
      : switch (widget.leg.mode) {
          TransportMode.flight => l.progressDelayQuestionLand,
          _ => l.progressDelayQuestionArrive,
        };

  Future<void> _pickOther() async {
    final now = _now;
    final seed = _chosen ?? _base;
    final initial = PlaceClock.wall(_zone, seed);
    final date = await showDatePicker(
      context: context,
      initialDate: initial,
      firstDate: PlaceClock.today(_zone, now),
      lastDate: PlaceClock.today(_zone, now.add(const Duration(days: 365))),
    );
    if (!mounted || date == null) return;
    final time = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(initial),
    );
    if (!mounted || time == null) return;
    setState(() {
      _chosen = PlaceClock.instant(
        _zone,
        DateTime(date.year, date.month, date.day, time.hour, time.minute),
      );
      _error = null;
      _tooLate = false;
    });
  }

  Future<void> _submit() async {
    final chosen = _chosen;
    if (chosen == null || _busy) return;
    setState(() {
      _busy = true;
      _error = null;
      _tooLate = false;
    });

    DateTime? departAt;
    DateTime? arriveAt;
    if (_departure) {
      departAt = chosen;
      // The arrival follows the departure by the same shift, so the senders
      // see one change rather than two that disagree.
      final oldDepart = widget.leg.expectedDepartAt ?? _planned;
      final oldArrive =
          widget.leg.expectedArriveAt ?? widget.leg.scheduledArriveAt;
      if (oldDepart != null && oldArrive != null) {
        arriveAt = oldArrive.add(chosen.difference(oldDepart));
      }
    } else {
      arriveAt = chosen;
    }

    final result = await sendEstimate(
      ref,
      context,
      journeyId: widget.journeyId,
      legId: widget.leg.legId,
      expectedDepartAt: departAt,
      expectedArriveAt: arriveAt,
    );
    if (!mounted) return;
    if (result.failure == null) {
      AppSnack.success(context, L.of(context).progressSent);
      Navigator.of(context).maybePop();
      return;
    }
    setState(() {
      _busy = false;
      _error = result.failure;
      _tooLate = result.code == 'progress_estimate_too_late';
    });
  }

  Widget _choice(String label, DateTime time) {
    final c = context.colors;
    final text = Theme.of(context).textTheme;
    final selected = _chosen == time;
    final clock = _clock(time);

    return Semantics(
      button: true,
      selected: selected,
      label: '$label, $clock',
      excludeSemantics: true,
      child: InkWell(
        onTap: _busy
            ? null
            : () => setState(() {
                _chosen = time;
                _error = null;
                _tooLate = false;
              }),
        child: Container(
          constraints: AppSpace.tapConstraints,
          padding: const EdgeInsets.symmetric(
            horizontal: AppSpace.md,
            vertical: AppSpace.sm,
          ),
          child: Row(
            children: [
              Icon(
                selected
                    ? Icons.check_circle_rounded
                    : Icons.radio_button_unchecked_rounded,
                size: AppIconSize.medium,
                color: selected ? c.brandInk : c.textTertiary,
              ),
              const SizedBox(width: AppSpace.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(label, style: text.titleSmall),
                    Text(
                      clock,
                      style: text.bodySmall?.copyWith(color: c.textSecondary),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l = L.of(context);
    final c = context.colors;
    final text = Theme.of(context).textTheme;

    // Counted from the planned time while it is still ahead, so the label
    // says how late; once it has passed, counted from now.
    final base = _base;
    final late = base == _planned;
    final choices = [
      (
        late ? l.progressDelayLate30 : l.progressDelayIn30,
        base.add(const Duration(minutes: 30)),
      ),
      (
        late ? l.progressDelayLate1Hour : l.progressDelayIn1Hour,
        base.add(const Duration(hours: 1)),
      ),
      (
        late ? l.progressDelayLate2Hours : l.progressDelayIn2Hours,
        base.add(const Duration(hours: 2)),
      ),
    ];

    return AppSheet(
      title: l.progressDelayTitle,
      footer: AppButton(
        label: l.progressDelaySubmit,
        isLoading: _busy,
        onPressed: _chosen == null || _busy ? null : _submit,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(_question(l), style: text.titleSmall),
          const SizedBox(height: AppSpace.lg),
          AppInsetGroup(
            padding: const EdgeInsets.symmetric(vertical: AppSpace.xs),
            child: Column(
              children: [
                for (final (index, choice) in choices.indexed) ...[
                  if (index > 0)
                    Divider(height: 1, color: c.hairline, indent: AppSpace.md),
                  _choice(choice.$1, choice.$2),
                ],
              ],
            ),
          ),
          const SizedBox(height: AppSpace.sm),
          AppButton(
            label: l.progressDelayOther,
            icon: Icons.edit_calendar_outlined,
            variant: AppButtonVariant.tertiary,
            onPressed: _busy ? null : _pickOther,
          ),
          if (_chosen != null) ...[
            const SizedBox(height: AppSpace.md),
            Text(
              l.progressDelayNewTime(_clock(_chosen!)),
              style: text.titleSmall,
            ),
          ],
          if (_error != null) ...[
            const SizedBox(height: AppSpace.md),
            InfoNotice(
              message: _error!,
              tone: StatusTone.bad,
              icon: Icons.error_outline_rounded,
              actionLabel: _tooLate ? l.progressDelayChangeTimes : null,
              onAction: _tooLate
                  ? () => context.openChangeTimes(widget.journeyId)
                  : null,
            ),
          ],
          const SizedBox(height: AppSpace.md),
          Text(
            l.progressDelayNote,
            style: text.bodySmall?.copyWith(color: c.textSecondary),
          ),
        ],
      ),
    );
  }
}
