import 'package:flutter/material.dart';

import '../../design/components/primitives.dart';
import '../../design/components/status.dart';
import '../../design/tokens.dart';
import '../../l10n/app_localizations.dart';

List<String> timingCoordinationLabels(
  L l,
  Iterable<String> codes, {
  bool needsCoordination = false,
}) => [
  if (codes.contains('pickup_within_ready_window')) l.pickupTimingDiscuss,
  if (codes.contains('delivery_before_deadline')) l.deliveryDeadlineDiscuss,
  if (needsCoordination &&
      !codes.contains('pickup_within_ready_window') &&
      !codes.contains('delivery_before_deadline'))
    l.scheduleTimingDiscuss,
];

class TimingCoordinationNotice extends StatelessWidget {
  const TimingCoordinationNotice({required this.labels, super.key});

  final List<String> labels;

  @override
  Widget build(BuildContext context) {
    if (labels.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: AppSpace.sm),
      child: InfoNotice(
        message: labels.join('\n'),
        icon: Icons.schedule_outlined,
        tone: StatusTone.waiting,
      ),
    );
  }
}
