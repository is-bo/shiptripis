/// Editing a request's pickup window and deadline.
///
/// Full-screen page that patches only the three date fields. The fixed price
/// stays locked on the server (no extra charge and no refund of any
/// difference). Any pending offer is withdrawn when dates change.
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/api/api_exception.dart';
import '../../core/api/error_codes.dart';
import '../../core/format/locale_formats.dart';
import '../../core/time/clock.dart';
import '../../core/time/place_clock.dart';
import '../../data/repositories.dart';
import '../../design/components/feedback.dart';
import '../../design/components/navigation.dart';
import '../../design/components/primitives.dart';
import '../../design/components/status.dart';
import '../../design/layout/app_scaffold.dart';
import '../../design/tokens.dart';
import '../../l10n/app_localizations.dart';
import '../auth/email_gate.dart';
import 'request_quick_times.dart';

class RequestDatesSheet extends ConsumerStatefulWidget {
  const RequestDatesSheet({
    required this.requestId,
    required this.initialReadyStart,
    required this.initialReadyEnd,
    required this.initialDeadline,
    this.pickupZone,
    this.deliveryZone,
    this.pickupCity,
    this.deliveryCity,
    super.key,
  });

  final int requestId;
  final DateTime? initialReadyStart;
  final DateTime? initialReadyEnd;
  final DateTime? initialDeadline;
  final String? pickupZone;
  final String? deliveryZone;
  final String? pickupCity;
  final String? deliveryCity;

  @override
  ConsumerState<RequestDatesSheet> createState() => _RequestDatesSheetState();
}

class _RequestDatesSheetState extends ConsumerState<RequestDatesSheet> {
  DateTime? _readyStart;
  DateTime? _readyEnd;
  DateTime? _deadline;
  bool _busy = false;
  String? _notice;

  @override
  void initState() {
    super.initState();
    _readyStart = widget.initialReadyStart;
    _readyEnd = widget.initialReadyEnd;
    _deadline = widget.initialDeadline;
  }

  Future<void> _pickReadyStart() async {
    final value = await pickMomentInZone(
      context,
      current: _readyStart,
      notBefore: null,
      zone: widget.pickupZone,
    );
    if (!mounted || value == null) return;
    setState(() {
      _readyStart = value;
      if (_readyEnd != null && !_readyEnd!.isAfter(value)) _readyEnd = null;
    });
  }

  Future<void> _pickReadyEnd() async {
    final value = await pickMomentInZone(
      context,
      current: _readyEnd,
      notBefore: _readyStart,
      zone: widget.pickupZone,
    );
    if (!mounted || value == null) return;
    setState(() {
      _readyEnd = value;
      if (_deadline != null && _deadline!.isBefore(value)) _deadline = null;
    });
  }

  Future<void> _pickDeadline() async {
    final value = await pickMomentInZone(
      context,
      current: _deadline,
      notBefore: _readyEnd,
      zone: widget.deliveryZone,
    );
    if (!mounted || value == null) return;
    setState(() => _deadline = value);
  }

  Map<String, String> _problems(L l, DateTime now) {
    final problems = <String, String>{};
    final start = _readyStart;
    final end = _readyEnd;
    final deadline = _deadline;
    if (start == null) {
      problems['ready_window_start'] = l.validationRequired;
    }
    if (end == null) {
      problems['ready_window_end'] = l.validationRequired;
    } else if (start != null && !end.isAfter(start)) {
      problems['ready_window_end'] = l.validationReadyWindowOrder;
    }
    if (deadline == null) {
      problems['deadline_at'] = l.validationRequired;
    } else if (!deadline.isAfter(now)) {
      problems['deadline_at'] = l.validationDateInPast;
    } else if (end != null && deadline.isBefore(end)) {
      problems['deadline_at'] = l.validationDeadlineBeforeReady;
    }
    return problems;
  }

  Map<String, dynamic> get _changes => {
    if (_readyStart != null && _readyStart != widget.initialReadyStart)
      'ready_window_start': _readyStart!.toUtc().toIso8601String(),
    if (_readyEnd != null && _readyEnd != widget.initialReadyEnd)
      'ready_window_end': _readyEnd!.toUtc().toIso8601String(),
    if (_deadline != null && _deadline != widget.initialDeadline)
      'deadline_at': _deadline!.toUtc().toIso8601String(),
  };

  Future<void> _save() async {
    if (_busy) return;
    final l = L.of(context);
    final changes = _changes;
    if (changes.isEmpty || _problems(l, ref.read(clockProvider)()).isNotEmpty) {
      return;
    }
    setState(() {
      _busy = true;
      _notice = null;
    });
    try {
      await ref
          .read(requestRepositoryProvider)
          .update(widget.requestId, changes);
      if (mounted) Navigator.of(context).pop(true);
    } on ApiException catch (error) {
      if (!mounted) return;
      if (isEmailVerificationRequired(error)) {
        await handleEmailVerificationRequired(context, error);
        return;
      }
      final stale = error.statusCode == 400;
      setState(() {
        _notice = switch (error.code) {
          ApiErrorCode.parcelHasDeal ||
          ApiErrorCode.parcelNotUpdatable => l.updateParcelNotAllowed,
          _ =>
            stale ? l.updateParcelStale : describeFailure(context, error).body,
        };
      });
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
    final now = ref.watch(clockProvider)();
    final problems = _problems(l, now);
    final changes = _changes;
    final end = _readyEnd;
    final chipBase = end != null && end.isAfter(now) ? end : now;
    final deadlineChips = <(String, DateTime)>[
      (
        l.requestDeadlineSameDay,
        deadlineEndOfDayIn(widget.deliveryZone, chipBase, 0),
      ),
      (
        l.requestDeadlineNextDay,
        deadlineEndOfDayIn(widget.deliveryZone, chipBase, 1),
      ),
      (
        l.requestDeadlineThreeDays,
        deadlineEndOfDayIn(widget.deliveryZone, chipBase, 3),
      ),
    ];
    final pickupLabel = widget.pickupCity?.trim().isNotEmpty == true
        ? widget.pickupCity!.trim()
        : widget.pickupZone;
    final deliveryLabel = widget.deliveryCity?.trim().isNotEmpty == true
        ? widget.deliveryCity!.trim()
        : widget.deliveryZone;
    final pickupDiffers =
        widget.pickupZone != null &&
        PlaceClock.differsFromDevice(widget.pickupZone!, _readyStart ?? now);
    final deliveryDiffers =
        widget.deliveryZone != null &&
        PlaceClock.differsFromDevice(widget.deliveryZone!, _deadline ?? now);
    final pickupError =
        problems['ready_window_start'] ?? problems['ready_window_end'];

    return AppScaffold(
      topBar: AppTopBar(
        title: l.updateDatesTitle,
        subtitle: l.updateDatesSubtitle,
        showBack: true,
      ),
      body: ListView(
        padding: AppScrollPadding.pageWithFooter(context, top: AppSpace.sm),
        children: [
          if (_notice != null) ...[
            InfoNotice(
              message: _notice!,
              tone: StatusTone.waiting,
              icon: Icons.sync_problem_rounded,
            ),
            const SizedBox(height: AppSpace.md),
          ],
          Text(
            l.updateDatesWindowLabel,
            style: text.titleSmall?.copyWith(color: c.textSecondary),
          ),
          const SizedBox(height: AppSpace.sm),
          AppRowCard(
            children: [
              AppRow(
                icon: Icons.event_available_outlined,
                title: _readyStart == null
                    ? l.updateDatesFromEmpty
                    : l.updateDatesFromValue(
                        LocaleFormats.dateTime(
                          locale,
                          _readyStart!,
                          zone: widget.pickupZone,
                        ),
                      ),
                subtitle: pickupDiffers && pickupLabel != null
                    ? l.journeyLocalTime(pickupLabel)
                    : null,
                trailing: Icon(
                  Icons.expand_more_rounded,
                  color: c.textTertiary,
                ),
                onTap: _busy ? null : _pickReadyStart,
              ),
              AppRow(
                icon: Icons.event_busy_outlined,
                title: _readyEnd == null
                    ? l.updateDatesUntilEmpty
                    : l.updateDatesUntilValue(
                        LocaleFormats.dateTime(
                          locale,
                          _readyEnd!,
                          zone: widget.pickupZone,
                        ),
                      ),
                trailing: Icon(
                  Icons.expand_more_rounded,
                  color: c.textTertiary,
                ),
                onTap: _busy ? null : _pickReadyEnd,
              ),
            ],
          ),
          if (pickupError != null) ...[
            const SizedBox(height: AppSpace.xs),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: AppSpace.xs),
              child: Text(
                pickupError,
                style: text.bodySmall?.copyWith(color: c.danger),
              ),
            ),
          ],
          const SizedBox(height: AppSpace.xs),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: AppSpace.xs),
            child: Text(
              l.requestReadyWindowHelp,
              style: text.bodySmall?.copyWith(color: c.textTertiary),
            ),
          ),
          const SizedBox(height: AppSpace.lg),
          Text(
            l.updateDatesArriveLabel,
            style: text.titleSmall?.copyWith(color: c.textSecondary),
          ),
          const SizedBox(height: AppSpace.sm),
          Wrap(
            spacing: AppSpace.sm,
            runSpacing: AppSpace.xs,
            children: [
              for (final (label, value) in deadlineChips)
                ChoiceChip(
                  label: Text(label),
                  selected: _deadline == value,
                  onSelected: _busy
                      ? null
                      : (selected) {
                          if (selected) setState(() => _deadline = value);
                        },
                ),
            ],
          ),
          const SizedBox(height: AppSpace.sm),
          AppRowCard(
            children: [
              AppRow(
                icon: Icons.calendar_today_outlined,
                title: _deadline == null
                    ? l.actionSelect
                    : l.updateDatesByValue(
                        LocaleFormats.dateTime(
                          locale,
                          _deadline!,
                          zone: widget.deliveryZone,
                        ),
                      ),
                subtitle: deliveryDiffers && deliveryLabel != null
                    ? l.journeyLocalTime(deliveryLabel)
                    : (widget.deliveryCity?.trim().isNotEmpty == true
                          ? l.journeyLocalTime(widget.deliveryCity!.trim())
                          : null),
                trailing: Icon(
                  Icons.expand_more_rounded,
                  color: c.textTertiary,
                ),
                onTap: _busy ? null : _pickDeadline,
              ),
            ],
          ),
          if (problems['deadline_at'] case final error?) ...[
            const SizedBox(height: AppSpace.xs),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: AppSpace.xs),
              child: Text(
                error,
                style: text.bodySmall?.copyWith(color: c.danger),
              ),
            ),
          ],
          const SizedBox(height: AppSpace.md),
          HintLine(text: l.updateParcelOffersNote),
        ],
      ),
      footer: AppButton(
        label: l.updateDatesSave,
        isLoading: _busy,
        onPressed: _busy || changes.isEmpty || problems.isNotEmpty
            ? null
            : _save,
      ),
    );
  }
}
