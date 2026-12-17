/// Editing a request's pickup window and deadline.
///
/// The route is fixed by the price paid and can no longer be changed; this
/// sheet only patches the three date fields. Used to extend a passed deadline
/// and by the partial-match date update.
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/api/api_exception.dart';
import '../../core/api/error_codes.dart';
import '../../core/format/locale_formats.dart';
import '../../core/time/place_clock.dart';
import '../../data/repositories.dart';
import '../../design/components/feedback.dart';
import '../../design/components/forms.dart';
import '../../design/components/primitives.dart';
import '../../design/components/sheets.dart';
import '../../design/components/status.dart';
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
    super.key,
  });

  final int requestId;
  final DateTime? initialReadyStart;
  final DateTime? initialReadyEnd;
  final DateTime? initialDeadline;
  final String? pickupZone;
  final String? deliveryZone;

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

  Map<String, String> _problems(L l) {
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
    } else if (!deadline.isAfter(DateTime.now())) {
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
    if (changes.isEmpty || _problems(l).isNotEmpty) return;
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
    final locale = Localizations.localeOf(context);
    final problems = _problems(l);
    final changes = _changes;
    final now = DateTime.now();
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
    final pickupDiffers =
        widget.pickupZone != null &&
        PlaceClock.differsFromDevice(
          widget.pickupZone!,
          _readyStart ?? DateTime.now(),
        );
    final deliveryDiffers =
        widget.deliveryZone != null &&
        PlaceClock.differsFromDevice(
          widget.deliveryZone!,
          _deadline ?? DateTime.now(),
        );

    return AppSheet(
      title: l.updateParcelDates,
      footer: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          AppButton(
            label: l.updateParcelConfirm,
            isLoading: _busy,
            onPressed: _busy || changes.isEmpty || problems.isNotEmpty
                ? null
                : _save,
          ),
          const SizedBox(height: AppSpace.xs),
          AppButton(
            label: l.actionCancel,
            variant: AppButtonVariant.secondary,
            onPressed: _busy ? null : () => Navigator.of(context).pop(),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (_notice != null) ...[
            InfoNotice(
              message: _notice!,
              tone: StatusTone.waiting,
              icon: Icons.sync_problem_rounded,
            ),
            const SizedBox(height: AppSpace.md),
          ],
          AppSelectField(
            label: l.requestReadyFrom,
            isRequired: true,
            placeholder: l.actionSelect,
            value: _readyStart == null
                ? null
                : LocaleFormats.dateTime(
                    locale,
                    _readyStart!,
                    zone: widget.pickupZone,
                  ),
            helper: widget.pickupZone != null && pickupDiffers
                ? l.journeyLocalTime(widget.pickupZone!)
                : l.requestReadyWindowHelp,
            errorText: problems['ready_window_start'],
            icon: Icons.event_available_rounded,
            onTap: _pickReadyStart,
          ),
          const SizedBox(height: AppSpace.md),
          AppSelectField(
            label: l.requestReadyUntil,
            isRequired: true,
            placeholder: l.actionSelect,
            value: _readyEnd == null
                ? null
                : LocaleFormats.dateTime(
                    locale,
                    _readyEnd!,
                    zone: widget.pickupZone,
                  ),
            errorText: problems['ready_window_end'],
            icon: Icons.event_busy_rounded,
            onTap: _pickReadyEnd,
          ),
          const SizedBox(height: AppSpace.md),
          if (deadlineChips.isNotEmpty) ...[
            Wrap(
              spacing: AppSpace.sm,
              runSpacing: AppSpace.xs,
              children: [
                for (final (label, value) in deadlineChips)
                  ChoiceChip(
                    label: Text(label),
                    selected: _deadline == value,
                    onSelected: (selected) {
                      if (selected) setState(() => _deadline = value);
                    },
                  ),
                ChoiceChip(
                  label: Text(l.requestDeadlineChoose),
                  selected: false,
                  onSelected: (value) {
                    if (value) _pickDeadline();
                  },
                ),
              ],
            ),
            const SizedBox(height: AppSpace.md),
          ],
          AppSelectField(
            label: l.requestDeadline,
            isRequired: true,
            placeholder: l.actionSelect,
            value: _deadline == null
                ? null
                : LocaleFormats.dateTime(
                    locale,
                    _deadline!,
                    zone: widget.deliveryZone,
                  ),
            helper: widget.deliveryZone != null && deliveryDiffers
                ? l.journeyLocalTime(widget.deliveryZone!)
                : l.requestDeadlineHelp,
            errorText: problems['deadline_at'],
            icon: Icons.flag_outlined,
            onTap: _pickDeadline,
          ),
          const SizedBox(height: AppSpace.md),
          InfoNotice(
            message: [
              l.updateParcelOffersNote,
              l.updateParcelMoneyNote,
            ].join('\n'),
            tone: StatusTone.waiting,
            icon: Icons.info_outline_rounded,
          ),
        ],
      ),
    );
  }
}
