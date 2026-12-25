/// The currency prices are shown in. It belongs to the phone, like the
/// language; what a payment is taken in follows the place, not this choice.
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/local_currency.dart';
import '../../core/money/local_prices.dart';
import '../../design/components/flag.dart';
import '../../design/components/navigation.dart';
import '../../design/components/primitives.dart';
import '../../design/layout/app_scaffold.dart';
import '../../design/tokens.dart';
import '../../l10n/app_localizations.dart';

class CurrencyScreen extends ConsumerWidget {
  const CurrencyScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = L.of(context);
    final c = context.colors;
    final text = Theme.of(context).textTheme;
    final chosen = ref.watch(currencyProvider);

    return AppScaffold(
      topBar: AppTopBar(title: l.currencyTitle, showBack: true),
      body: ListView(
        padding: AppScrollPadding.page(context),
        children: [
          Text(
            l.currencyHelp,
            style: text.bodyLarge?.copyWith(color: c.textSecondary),
          ),
          const SizedBox(height: AppSpace.lg),
          AppRowCard(
            children: [
              for (final MapEntry(key: code, value: country)
                  in localCurrencyFlags.entries)
                MergeSemantics(
                  child: Semantics(
                    selected: code == chosen,
                    child: AppRow(
                      leading: ClipRRect(
                        borderRadius: AppRadius.rXs,
                        child: SizedBox(
                          width: 26,
                          height: 18,
                          child: CountryFlag(country),
                        ),
                      ),
                      title: l.currencyName(code),
                      trailing: code == chosen
                          ? Icon(
                              Icons.check_rounded,
                              size: AppIconSize.large,
                              color: c.brandInk,
                            )
                          : Text(
                              code,
                              style: text.bodyLarge?.copyWith(
                                color: c.textSecondary,
                              ),
                            ),
                      onTap: () =>
                          ref.read(currencyProvider.notifier).set(code),
                    ),
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }
}
