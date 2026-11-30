import 'package:flutter/material.dart';

import '../../core/format/locale_formats.dart';
import '../../design/components/forms.dart';
import '../../design/tokens.dart';
import '../../domain/offer.dart';
import '../../l10n/app_localizations.dart';

class OfferTimingEditor extends StatefulWidget {
  const OfferTimingEditor({
    required this.defaults,
    required this.value,
    required this.onChanged,
    this.showErrors = false,
    this.enabled = true,
    super.key,
  });

  final OfferTiming defaults;
  final OfferTiming? value;
  final ValueChanged<OfferTiming?> onChanged;
  final bool showErrors;
  final bool enabled;

  @override
  State<OfferTimingEditor> createState() => _OfferTimingEditorState();
}

class _OfferTimingEditorState extends State<OfferTimingEditor> {
  Future<void> _pickPickup(OfferTiming timing) async {
    final now = DateTime.now();
    final arrival = timing.deliveryAt.toLocal();
    if (!now.isBefore(arrival)) return;
    final pickup = timing.pickupAt.toLocal();
    final initial = pickup.isBefore(now)
        ? now
        : pickup.isAfter(arrival)
        ? arrival
        : pickup;
    final date = await showDatePicker(
      context: context,
      initialDate: initial,
      firstDate: now,
      lastDate: arrival,
    );
    if (!mounted || date == null) return;
    final time = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(initial),
    );
    if (!mounted || time == null) return;
    widget.onChanged(
      OfferTiming(
        pickupAt: DateTime(date.year, date.month, date.day, time.hour, time.minute),
        deliveryAt: timing.deliveryAt,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l = L.of(context);
    final timing = widget.value;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        CheckboxListTile(
          contentPadding: EdgeInsets.zero,
          controlAffinity: ListTileControlAffinity.leading,
          title: Text(l.offerTimingOptIn),
          subtitle: Text(l.offerTimingOptInBody),
          value: timing != null,
          onChanged: widget.enabled
              ? (selected) => widget.onChanged(selected == true ? widget.defaults : null)
              : null,
        ),
        if (timing != null) ...[
          const SizedBox(height: AppSpace.sm),
          AppSelectField(
            label: l.offerTimingPickup,
            placeholder: l.offerTimingPickup,
            value: _formatMoment(context, timing.pickupAt),
            icon: Icons.calendar_today_outlined,
            trailingIcon: Icons.edit_outlined,
            errorText: widget.showErrors && !timing.isValid
                ? l.offerTimingInvalidPickup
                : null,
            enabled: widget.enabled && timing.deliveryAt.isAfter(DateTime.now()),
            onTap: () => _pickPickup(timing),
          ),
          const SizedBox(height: AppSpace.md),
          _TimingMoment(label: l.offerTimingArrival, value: timing.deliveryAt),
        ],
      ],
    );
  }
}

class OfferTimingSummary extends StatelessWidget {
  const OfferTimingSummary({required this.timing, this.isTripSchedule = false, super.key});

  final OfferTiming timing;
  final bool isTripSchedule;

  @override
  Widget build(BuildContext context) {
    final l = L.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          isTripSchedule ? l.offerTimingTripTitle : l.offerTimingProposedTitle,
          style: Theme.of(context).textTheme.titleSmall,
        ),
        const SizedBox(height: AppSpace.sm),
        _TimingMoment(
          label: isTripSchedule ? l.offerTimingDeparture : l.offerTimingPickup,
          value: timing.pickupAt,
        ),
        const SizedBox(height: AppSpace.sm),
        _TimingMoment(label: l.offerTimingArrival, value: timing.deliveryAt),
      ],
    );
  }
}

class _TimingMoment extends StatelessWidget {
  const _TimingMoment({required this.label, required this.value});

  final String label;
  final DateTime value;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(label, style: Theme.of(context).textTheme.labelLarge),
      Text(_formatMoment(context, value)),
    ],
  );
}

String _formatMoment(BuildContext context, DateTime value) {
  final locale = Localizations.localeOf(context);
  final offset = value.toLocal().timeZoneOffset;
  final sign = offset.isNegative ? '−' : '+';
  final hours = offset.inHours.abs().toString().padLeft(2, '0');
  final minutes = (offset.inMinutes.abs() % 60).toString().padLeft(2, '0');
  return '${LocaleFormats.preciseDateTime(locale, value)} · '
      '\u2066UTC$sign$hours:$minutes\u2069';
}
