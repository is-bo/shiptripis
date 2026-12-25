/// A parcel's product lines as the server stored them.
library;

import 'package:flutter/material.dart';

import '../../core/money/money.dart';
import '../../design/components/money.dart';
import '../../design/components/primitives.dart';
import '../../design/tokens.dart';
import '../../domain/parcel_catalogue.dart';
import '../../l10n/app_localizations.dart';
import '../common/formatters.dart';
import 'request_labels.dart';

/// The "Products" title and one block per line.
class ProductLines extends StatelessWidget {
  const ProductLines({required this.products, super.key});

  final List<ParcelProduct> products;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(
        L.of(context).parcelProducts,
        style: Theme.of(
          context,
        ).textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700),
      ),
      for (final product in products) _ProductLine(product: product),
    ],
  );
}

/// Stored labels, description, quantity, total weight and, where the server
/// sends it (the sender's own parcel), total value. Envelope lines carry no
/// description, quantity or weight.
class _ProductLine extends StatelessWidget {
  const _ProductLine({required this.product});

  final ParcelProduct product;

  @override
  Widget build(BuildContext context) {
    final l = L.of(context);
    final locale = Localizations.localeOf(context);
    final text = Theme.of(context).textTheme;
    final name = productSnapshotLabel(locale, product);
    final description = product.description?.trim() ?? '';
    final value = product.totalValueEurCents > 0
        ? Money.eurCents(product.totalValueEurCents)
        : null;

    return Padding(
      padding: const EdgeInsets.only(top: AppSpace.md),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (name.isNotEmpty)
            Text(
              name,
              style: text.titleSmall?.copyWith(fontWeight: FontWeight.w700),
            ),
          if (!product.isEnvelope && description.isNotEmpty) ...[
            const SizedBox(height: AppSpace.xs),
            Text(
              description,
              style: text.bodyMedium?.copyWith(
                color: context.colors.textSecondary,
              ),
            ),
          ],
          if (!product.isEnvelope) ...[
            DetailRow(
              label: l.parcelQuantity,
              value: Text('${product.quantity}'),
            ),
            if (product.totalWeightKg != null)
              DetailRow(
                label: l.parcelLineWeight,
                value: Text(formatWeight(context, product.totalWeightKg)),
              ),
            if (value != null)
              DetailRow(
                label: l.parcelLineValue,
                value: MoneyText.exact(
                  value,
                  semanticPrefix: l.parcelLineValue,
                ),
              ),
          ],
        ],
      ),
    );
  }
}
