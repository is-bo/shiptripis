/// Money presentation.
///
/// Three rules this file exists to enforce:
///
/// 1. **Every figure is a server value.** [Money] has no arithmetic, so a
///    breakdown here is a list of amounts the API returned, not a sum computed
///    on the device. A total that the API does not provide does not get shown.
///
/// 2. **Each side sees only its own figures.** The sender sees only what they
///    pay in total and what comes back to them; the traveler sees only what
///    they are paid. Neither sees Wassla's fee, a commission rate, a split, or
///    the other side's amount.
///
/// 3. **A credited payment is a subtraction, labelled as already paid.** It
///    must never sit in a list of charges where it reads as another cost.
library;

import 'package:flutter/material.dart';

import '../../core/money/local_prices.dart';
import '../../core/money/money.dart';
import '../../l10n/app_localizations.dart';
import '../tokens.dart';
import '../typography.dart';
import 'primitives.dart';
import 'status.dart';

String dzdRateEquation(BuildContext context, String rate) {
  final equation = '1 EUR = $rate DZD';
  return Directionality.of(context) == TextDirection.rtl
      ? '\u2066$equation\u2069'
      : equation;
}

/// A single amount, locale-formatted, with tabular figures.
class MoneyText extends StatelessWidget {
  const MoneyText(
    this.amount, {
    required MoneySide this.side,
    this.showEuros = false,
    this.alignment = CrossAxisAlignment.end,
    this.style,
    this.color,
    this.size = AppTypography.body,
    this.weight = 600,
    this.semanticPrefix,
    super.key,
  });

  /// An amount that stays in its own currency (declared parcel value, dinar
  /// conversion figures), never converted to a local estimate.
  const MoneyText.exact(
    this.amount, {
    this.style,
    this.color,
    this.size = AppTypography.body,
    this.weight = 600,
    this.semanticPrefix,
    super.key,
  }) : side = null,
       showEuros = false,
       alignment = CrossAxisAlignment.end;

  final Money amount;
  final MoneySide? side;

  /// When true and a local rate is active, shows the canonical euros under
  /// the local figure. Use only where there is room for two lines.
  final bool showEuros;
  final CrossAxisAlignment alignment;
  final TextStyle? style;
  final Color? color;
  final double size;
  final int weight;

  /// Prepended for screen readers, e.g. "You pay". Without it an amount read
  /// out of context is just a number.
  final String? semanticPrefix;

  @override
  Widget build(BuildContext context) {
    final locale = Localizations.localeOf(context);
    final euros = amount.format(locale);
    final local = side == null ? null : amount.localOf(context, side!);
    final textStyle =
        style ??
        AppTypography.money(context, color: color, size: size, weight: weight);

    if (local == null) {
      return Semantics(
        label: semanticPrefix == null ? euros : '$semanticPrefix $euros',
        excludeSemantics: true,
        child: Text(
          euros,
          style: textStyle,
          // Amounts never wrap. A wrapped price is unreadable and a wrapped
          // price in a payment summary is alarming.
          maxLines: 1,
          softWrap: false,
          overflow: TextOverflow.visible,
        ),
      );
    }

    final localText = local.format(locale);
    final spoken = L.of(context).a11yMoneyEstimate(localText, euros);
    final main = Text(
      localText,
      style: textStyle,
      maxLines: 1,
      softWrap: false,
      overflow: TextOverflow.visible,
    );

    return Semantics(
      label: semanticPrefix == null ? spoken : '$semanticPrefix $spoken',
      excludeSemantics: true,
      child: showEuros
          ? Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: alignment,
              children: [
                main,
                Text(
                  euros,
                  style: AppTypography.money(
                    context,
                    color: context.colors.textSecondary,
                    size: AppTypography.label,
                    weight: 400,
                  ),
                  maxLines: 1,
                  softWrap: false,
                  overflow: TextOverflow.visible,
                ),
              ],
            )
          : main,
    );
  }
}

/// The single figure a screen is about — the amount on a payment screen, what
/// is on its way to a traveler. Large and white on the navy card.
class MoneyHero extends StatelessWidget {
  const MoneyHero({
    required this.amount,
    required this.label,
    required MoneySide this.side,
    this.subline,
    this.caption,
    super.key,
  }) : charged = null;

  /// An amount that is never estimated: an exact [charged] card amount with
  /// [amount] (euros) under it, a euro-only payment hero (with optional
  /// [subline] such as "about 135 AED"), or a dinar figure.
  const MoneyHero.exact({
    required this.amount,
    required this.label,
    this.charged,
    this.subline,
    this.caption,
    super.key,
  }) : side = null;

  final Money amount;
  final String label;
  final MoneySide? side;

  /// Exact card amount charged or refunded by Stripe when not euros.
  final Money? charged;

  /// Custom line directly under the hero number (e.g. "You're sent €27.50",
  /// "From €27.50", or "about 135 AED"). On an estimated hero it is shown only
  /// when a local rate is active.
  final String? subline;
  final String? caption;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final text = Theme.of(context).textTheme;
    final locale = Localizations.localeOf(context);
    final quiet = c.onBrand.withValues(alpha: 0.86);
    final euros = amount.format(locale);
    final local = side == null ? null : amount.localOf(context, side!);

    final String heroText;
    final String? underText;
    final String spokenAmount;
    if (local != null) {
      heroText = local.format(locale);
      underText = subline ?? euros;
      spokenAmount = L.of(context).a11yMoneyEstimate(heroText, euros);
    } else if (charged != null) {
      heroText = charged!.format(locale);
      underText = subline ?? euros;
      spokenAmount = '$heroText, $euros';
    } else {
      heroText = euros;
      underText = side == null ? subline : null;
      spokenAmount = underText == null ? euros : '$euros, $underText';
    }

    return Semantics(
      label: ['$label $spokenAmount', ?caption].join('. '),
      excludeSemantics: true,
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.all(AppSpace.gutter),
        decoration: BoxDecoration(
          color: c.moneyCard,
          borderRadius: AppRadius.card,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(label, style: text.bodyLarge?.copyWith(color: quiet)),
            FittedBox(
              // A very large amount in a narrow column shrinks rather than
              // wrapping or clipping.
              fit: BoxFit.scaleDown,
              alignment: AlignmentDirectional.centerStart,
              child: Text(
                heroText,
                style: AppTypography.heroMoney(context, color: c.onBrand),
                maxLines: 1,
              ),
            ),
            if (underText != null)
              Text(underText, style: text.bodyMedium?.copyWith(color: quiet)),
            if (caption != null)
              Text(caption!, style: text.bodyMedium?.copyWith(color: quiet)),
          ],
        ),
      ),
    );
  }
}

/// One line in a breakdown.
@immutable
class MoneyLine {
  const MoneyLine({
    required this.label,
    required this.amount,
    this.note,
    this.isCredit = false,
    this.isTotal = false,
    this.rate,
  });

  /// A line that reduces what is owed — a credited deposit, a refund.
  /// Rendered with an explicit minus sign and in the success tone, so it can
  /// never be mistaken for another charge.
  const MoneyLine.credit({
    required String label,
    required Money amount,
    String? note,
  }) : this(label: label, amount: amount, note: note, isCredit: true);

  const MoneyLine.total({
    required String label,
    required Money amount,
    LocalRate? rate,
  }) : this(label: label, amount: amount, isTotal: true, rate: rate);

  final String label;
  final Money amount;
  final String? note;
  final bool isCredit;
  final bool isTotal;

  /// The rate of this one amount, when it is not the screen's.
  final LocalRate? rate;
}

/// A payment summary.
///
/// Composed of server values for one side only. [explainer] carries a short
/// note when needed — for example, that a payment already applied reduces what
/// remains to pay.
class MoneyBreakdown extends StatelessWidget {
  const MoneyBreakdown({
    required this.lines,
    required this.side,
    this.title,
    this.explainer,
    this.explainerTone = StatusTone.neutral,
    super.key,
  });

  final List<MoneyLine> lines;
  final MoneySide side;
  final String? title;
  final String? explainer;
  final StatusTone explainerTone;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final text = Theme.of(context).textTheme;

    return AppInsetGroup(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (title != null) ...[
            Text(title!, style: text.titleSmall),
            const SizedBox(height: AppSpace.md),
          ],
          for (final (i, line) in lines.indexed) ...[
            if (line.isTotal && i > 0)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: AppSpace.md),
                child: Divider(height: 1, color: c.hairlineStrong),
              ),
            _Line(line: line, side: side),
          ],
          if (explainer != null) ...[
            const SizedBox(height: AppSpace.md),
            _Explainer(text: explainer!, tone: explainerTone),
          ],
        ],
      ),
    );
  }
}

class _Line extends StatelessWidget {
  const _Line({required this.line, required this.side});

  final MoneyLine line;
  final MoneySide side;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final text = Theme.of(context).textTheme;
    final locale = Localizations.localeOf(context);

    final labelStyle = line.isTotal
        ? text.titleMedium
        : text.bodyMedium?.copyWith(color: c.textSecondary);

    final amountColor = line.isCredit ? c.success : c.textPrimary;

    // The minus is part of the rendered string rather than a separate glyph so
    // it stays attached to the amount when the locale mirrors the layout.
    final eurosRaw = line.amount.format(locale);
    final euros = line.isCredit ? '−$eurosRaw' : eurosRaw;
    final local = line.amount.localOf(context, side, rate: line.rate);
    final localRaw = local?.format(locale);
    final rendered = localRaw == null
        ? euros
        : (line.isCredit ? '−$localRaw' : localRaw);
    final spoken = localRaw == null
        ? rendered
        : L.of(context).a11yMoneyEstimate(localRaw, eurosRaw);

    final mainText = Text(
      rendered,
      style: AppTypography.money(
        context,
        color: amountColor,
        size: line.isTotal ? AppTypography.section : AppTypography.body,
        weight: line.isTotal ? 700 : 600,
      ),
      maxLines: 1,
      softWrap: false,
    );

    return Padding(
      padding: EdgeInsets.symmetric(
        vertical: line.isTotal ? AppSpace.xs : AppSpace.sm,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Semantics(
            label: '${line.label} ${line.isCredit ? 'minus ' : ''}$spoken',
            excludeSemantics: true,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.baseline,
              textBaseline: TextBaseline.alphabetic,
              children: [
                Expanded(child: Text(line.label, style: labelStyle)),
                const SizedBox(width: AppSpace.lg),
                if (local == null)
                  mainText
                else
                  Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      mainText,
                      Text(
                        euros,
                        style: AppTypography.money(
                          context,
                          color: c.textSecondary,
                          size: AppTypography.label,
                          weight: 400,
                        ),
                        maxLines: 1,
                        softWrap: false,
                      ),
                    ],
                  ),
              ],
            ),
          ),
          if (line.note != null) ...[
            const SizedBox(height: AppSpace.xs),
            Text(
              line.note!,
              style: text.bodySmall?.copyWith(color: c.textTertiary),
            ),
          ],
        ],
      ),
    );
  }
}

class _Explainer extends StatelessWidget {
  const _Explainer({required this.text, required this.tone});

  final String text;
  final StatusTone tone;

  @override
  Widget build(BuildContext context) {
    final style = StatusStyle.of(context, tone);
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(top: AppSpace.xs),
          child: Icon(
            Icons.info_outline_rounded,
            size: AppIconSize.small,
            color: tone == StatusTone.neutral
                ? context.colors.textTertiary
                : style.accent,
          ),
        ),
        const SizedBox(width: AppSpace.sm),
        Expanded(
          child: Text(
            text,
            style: Theme.of(context).textTheme.bodySmall?.copyWith(
              color: context.colors.textSecondary,
            ),
          ),
        ),
      ],
    );
  }
}

/// The Chargily conversion block.
///
/// Keeps the two currencies visually separate so nobody reads the dinar figure
/// as the price of the delivery. The euro amount is the marketplace truth; the
/// dinar amount is what one particular payment rail will charge, at a rate the
/// server froze for this attempt.
class ProviderConversion extends StatelessWidget {
  const ProviderConversion({
    required this.canonical,
    required this.charged,
    required this.canonicalLabel,
    required this.chargedLabel,
    required this.rateLabel,
    required this.footnote,
    super.key,
  });

  /// The EUR amount. Always the larger, calmer of the two figures.
  final Money canonical;

  /// What the provider will actually take, in its own currency.
  final Money charged;

  final String canonicalLabel;
  final String chargedLabel;

  /// Pre-formatted `€1 = X DA`, built from the server's own rate.
  final String rateLabel;

  final String footnote;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final text = Theme.of(context).textTheme;

    return AppInsetGroup(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _Pair(label: canonicalLabel, amount: canonical, emphasis: true),
          Padding(
            padding: const EdgeInsets.symmetric(vertical: AppSpace.md),
            child: Divider(height: 1, color: c.hairline),
          ),
          _Pair(label: chargedLabel, amount: charged, emphasis: false),
          const SizedBox(height: AppSpace.sm),
          Text(
            rateLabel,
            style: text.bodySmall?.copyWith(color: c.textTertiary),
          ),
          const SizedBox(height: AppSpace.md),
          _Explainer(text: footnote, tone: StatusTone.neutral),
        ],
      ),
    );
  }
}

class _Pair extends StatelessWidget {
  const _Pair({
    required this.label,
    required this.amount,
    required this.emphasis,
  });

  final String label;
  final Money amount;
  final bool emphasis;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.baseline,
      textBaseline: TextBaseline.alphabetic,
      children: [
        Expanded(
          child: Text(
            label,
            style: Theme.of(
              context,
            ).textTheme.bodyMedium?.copyWith(color: c.textSecondary),
          ),
        ),
        const SizedBox(width: AppSpace.lg),
        MoneyText.exact(
          amount,
          semanticPrefix: label,
          size: emphasis ? AppTypography.section : AppTypography.body,
          weight: emphasis ? 700 : 600,
          color: emphasis ? c.textPrimary : c.textSecondary,
        ),
      ],
    );
  }
}
