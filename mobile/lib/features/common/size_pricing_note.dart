/// Why a parcel's price is set by its size, in the server's own figures.
///
/// The rule that decides *whether* it is priced by size lives in
/// `lib/domain/pricing.dart`; this only renders the answer, never a comparison
/// of its own. Both weights arrive as server fields.
library;

import 'package:flutter/material.dart';

import '../../design/tokens.dart';
import '../../l10n/app_localizations.dart';
import 'formatters.dart';

class SizePricingNote extends StatelessWidget {
  const SizePricingNote({
    required this.chargeableKg,
    required this.actualKg,
    super.key,
  });

  final double? chargeableKg;
  final double? actualKg;

  @override
  Widget build(BuildContext context) {
    final chargeable = chargeableKg;
    final actual = actualKg;
    if (chargeable == null || actual == null) {
      return const SizedBox.shrink();
    }

    final l = L.of(context);
    final c = context.colors;
    final style = Theme.of(context).textTheme.bodySmall;

    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(top: AppSpace.xs),
          child: Icon(
            Icons.straighten_rounded,
            size: AppIconSize.small,
            color: c.textTertiary,
          ),
        ),
        const SizedBox(width: AppSpace.md),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                l.sizePricingCountsAs(
                  formatWeight(context, chargeable),
                  formatWeight(context, actual),
                ),
                style: style?.copyWith(color: c.textSecondary),
              ),
              const SizedBox(height: AppSpace.xs),
              Text(
                l.sizePricingWhy,
                style: style?.copyWith(color: c.textTertiary),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
