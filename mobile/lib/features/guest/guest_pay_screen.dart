/// Paying somebody else's delivery, from a link.
///
/// This is the only anonymous screen in the app, and it exists for a specific
/// person: a relative in Algiers who has no account, opened a link from a
/// message, and needs to pay for a parcel somebody in Europe is sending. It
/// therefore runs entirely outside the session — no auth header, no account,
/// no shell.
///
/// ## What it deliberately does not show
///
/// Nothing about the counterparty. The API's anonymous payload carries an
/// amount, a currency, a generic description, an expiry and the usable rails —
/// no names, no addresses, no parcel, no deal id. That is a privacy decision,
/// and this screen does not go looking for more.
///
/// ## The token
///
/// An opaque bearer string. It is never parsed, never logged, never persisted,
/// and never put in an analytics event. It reaches this screen as a route
/// parameter and goes straight back out in the two calls that need it.
///
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../app/local_currency.dart';
import '../../core/api/api_exception.dart';
import '../../core/api/error_codes.dart';
import '../../core/format/locale_formats.dart';
import '../../core/money/local_prices.dart';
import '../../data/repositories.dart';
import '../../design/components/feedback.dart';
import '../../design/components/forms.dart';
import '../../design/components/money.dart';
import '../../design/components/navigation.dart';
import '../../design/components/primitives.dart';
import '../../design/components/status.dart';
import '../../design/layout/app_scaffold.dart';
import '../../design/tokens.dart';
import '../../domain/payment.dart';
import '../../l10n/app_localizations.dart';
import '../common/payment_money.dart';
import '../common/terms_check_tile.dart';

final guestPaymentViewProvider = FutureProvider.autoDispose
    .family<GuestPaymentView, String>((ref, token) async {
      final repo = ref.watch(paymentRepositoryProvider);
      try {
        return await repo.guestView(token);
      } on ApiException catch (error) {
        if (error.code != ApiErrorCode.guestLinkInvalid) rethrow;
        return const GuestPaymentView(
          description: '',
          currency: 'EUR',
          providers: [],
          checkoutState: GuestCheckoutState.inactive,
        );
      }
    }, retry: (_, _) => null);

class GuestPayScreen extends ConsumerStatefulWidget {
  const GuestPayScreen({required this.token, super.key});

  /// Opaque. Never rendered, never stored.
  final String token;

  @override
  ConsumerState<GuestPayScreen> createState() => _GuestPayScreenState();
}

class _GuestPayScreenState extends ConsumerState<GuestPayScreen> {
  final _formKey = GlobalKey<FormState>();
  final _email = TextEditingController();
  PaymentProviderId? _selected;
  bool _acceptedTerms = false;
  bool _busy = false;
  bool _handedOff = false;

  void _checkAgain() => ref.invalidate(guestPaymentViewProvider(widget.token));

  @override
  void didUpdateWidget(GuestPayScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.token == oldWidget.token) return;
    _email.clear();
    _selected = null;
    _acceptedTerms = false;
    _busy = false;
    _handedOff = false;
  }

  @override
  void dispose() {
    _email.dispose();
    super.dispose();
  }

  Future<void> _pay() async {
    if (_busy || _handedOff || !_acceptedTerms) return;
    final current = ref.read(guestPaymentViewProvider(widget.token));
    final view = current.value;
    final provider = _selected;
    if (current.isLoading ||
        current.hasError ||
        view == null ||
        view.checkoutState != GuestCheckoutState.ready ||
        provider == null ||
        !view.providers.any((option) => option.provider == provider)) {
      return;
    }
    if (!(_formKey.currentState?.validate() ?? false)) return;

    setState(() => _busy = true);
    final l = L.of(context);
    // Only an address that will be used is sent. With receipts off the field
    // is not shown, and nothing typed into it earlier is collected.
    final wantsEmail = view.receiptEmailRequired;
    final token = widget.token;

    try {
      final checkout = await ref
          .read(paymentRepositoryProvider)
          .guestCheckout(
            token: token,
            provider: provider,
            payInEuros: ref.read(currencyProvider) == 'EUR',
            email: wantsEmail ? _email.text.trim() : '',
          );

      if (!mounted || token != widget.token) return;
      final uri = Uri.tryParse(checkout.checkoutUrl);
      if (uri == null || uri.scheme != 'https' || uri.host.isEmpty) {
        throw StateError('unusable checkout url');
      }

      final opened = await launchUrl(
        uri,
        // External, never an in-app webview: a card form inside somebody
        // else's app is the exact thing a payer should be suspicious of.
        mode: LaunchMode.externalApplication,
      );
      if (!mounted || token != widget.token) return;
      if (!opened) {
        AppSnack.info(context, l.paymentProviderUnavailable);
        return;
      }
      setState(() => _handedOff = true);
    } on ApiException catch (error) {
      if (!mounted || token != widget.token) return;
      if (error.kind != ApiFailureKind.conflict &&
          error.code.raw != 'payment_unavailable' &&
          error.code != ApiErrorCode.checkoutInProgress &&
          error.code != ApiErrorCode.paymentUnderReview &&
          error.code != ApiErrorCode.guestLinkInvalid) {
        AppSnack.failure(context, error);
      }
    } on StateError {
      if (!mounted || token != widget.token) return;
      AppSnack.info(context, l.paymentProviderUnavailable);
    } finally {
      if (mounted) {
        ref.invalidate(guestPaymentViewProvider(token));
        if (token == widget.token) setState(() => _busy = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = L.of(context);
    final view = ref.watch(guestPaymentViewProvider(widget.token));
    final state = view.value?.checkoutState;
    final picked =
        view.value?.providers.any((p) => p.provider == _selected) ?? false;
    final byCard = _selected != null
        ? _selected == PaymentProviderId.stripe
        : (view.value?.providers.any(
                (p) => p.provider == PaymentProviderId.stripe,
              ) ??
              false);
    final paymentMoney = PaymentMoney.of(ref, byCard: byCard);
    final waiting = state == GuestCheckoutState.inProgress;
    final canShowFooter =
        waiting ||
        (state == GuestCheckoutState.ready &&
            (_handedOff || view.hasError || view.value!.providers.isNotEmpty));

    return AppScaffold(
      topBar: AppTopBar(title: l.guestPayTitle),
      body: AsyncView<GuestPaymentView>(
        value: view,
        onRetry: _checkAgain,
        loading: () => const Padding(
          padding: EdgeInsets.all(AppSpace.gutter),
          child: SkeletonDetail(),
        ),
        data: (data) {
          final content = switch (data.checkoutState) {
            GuestCheckoutState.paid => _status(
              title: l.guestPaidTitle,
              body: l.guestPaidBodyPlain,
              icon: Icons.check_circle_outline_rounded,
            ),
            GuestCheckoutState.inactive => _status(
              title: l.guestPayInvalidTitle,
              body: l.guestPayInvalidBody,
              icon: Icons.link_off_rounded,
            ),
            GuestCheckoutState.inProgress => _status(
              title: l.paymentInProgressTitle,
              body: l.paymentUnderReviewBody,
              icon: Icons.hourglass_top_rounded,
            ),
            GuestCheckoutState.ready =>
              _handedOff
                  ? _AfterHandoff(view: data)
                  : PaymentMoneyScope(
                      mode: paymentMoney,
                      child: _PayForm(
                        formKey: _formKey,
                        email: _email,
                        view: data,
                        paymentMoney: paymentMoney,
                        selected: _selected,
                        acceptedTerms: _acceptedTerms,
                        onRefresh: _checkAgain,
                        onSelect: (provider) =>
                            setState(() => _selected = provider),
                        onTermsChanged: (accepted) =>
                            setState(() => _acceptedTerms = accepted),
                      ),
                    ),
          };
          if (!view.hasError) return content;
          return Column(
            children: [
              Padding(
                padding: const EdgeInsets.all(AppSpace.gutter),
                child: InfoNotice(message: l.paymentStatusRefreshFailed),
              ),
              Expanded(child: content),
            ],
          );
        },
      ),
      footer: !canShowFooter
          ? null
          : waiting || view.hasError || _handedOff
          ? AppButton(
              // A tap would be refused while a payment is under way: the one
              // thing to do is look again.
              label: l.paymentCheckAgain,
              icon: Icons.refresh_rounded,
              variant: AppButtonVariant.secondary,
              isLoading: view.isLoading,
              onPressed: view.isLoading ? null : _checkAgain,
            )
          : AppButton(
              label: _payLabel(context, l, view.value, _selected, paymentMoney),
              isLoading: _busy,
              onPressed: _busy || view.isLoading || !picked || !_acceptedTerms
                  ? null
                  : _pay,
            ),
    );
  }

  Widget _status({
    required String title,
    required String body,
    required IconData icon,
  }) => ListView(
    padding: AppScrollPadding.pageWithFooter(context),
    children: [AppEmptyState(title: title, body: body, icon: icon)],
  );
}

/// "Pay X" for the chosen rail, or "Pay by card" when Stripe offers the payer's
/// local currency.
String _payLabel(
  BuildContext context,
  L l,
  GuestPaymentView? view,
  PaymentProviderId? selected,
  PaymentMoney paymentMoney,
) {
  final locale = Localizations.localeOf(context);
  if (paymentMoney.isLocal) return l.paymentPayByCard;
  final canonical = view?.amount?.format(locale) ?? '';
  if (view == null || selected == null) return l.paymentPayAction(canonical);
  final rail = view.providers.where((p) => p.provider == selected).firstOrNull;
  final charge = rail?.settlementAmount;
  if (rail == null || charge == null) return l.paymentPayAction(canonical);
  return l.paymentPayAction(charge.format(locale));
}

class _PayForm extends StatelessWidget {
  const _PayForm({
    required this.formKey,
    required this.email,
    required this.view,
    required this.paymentMoney,
    required this.selected,
    required this.acceptedTerms,
    required this.onSelect,
    required this.onRefresh,
    required this.onTermsChanged,
  });

  final GlobalKey<FormState> formKey;
  final TextEditingController email;
  final GuestPaymentView view;
  final PaymentMoney paymentMoney;
  final PaymentProviderId? selected;
  final bool acceptedTerms;
  final ValueChanged<PaymentProviderId> onSelect;
  final VoidCallback onRefresh;
  final ValueChanged<bool> onTermsChanged;

  @override
  Widget build(BuildContext context) {
    final l = L.of(context);
    final c = context.colors;
    final locale = Localizations.localeOf(context);
    final amount = view.amount;

    // Already filtered server-side to rails usable right now, so an empty list
    // means there is genuinely no way to pay at this moment.
    if (view.providers.isEmpty) {
      return ListView(
        padding: AppScrollPadding.page(context),
        children: [
          AppEmptyState(
            title: l.paymentNoProvidersTitle,
            body: view.paymentUnavailable
                ? l.guestPaymentUnavailable
                : l.paymentNoProvidersBody,
            icon: Icons.credit_card_off_rounded,
            actionLabel: l.paymentCheckAgain,
            onAction: onRefresh,
          ),
        ],
      );
    }

    // The amount leads, named in the reader's language; then who is asking;
    // then — only if a receipt will really be sent — where to send it.
    final purpose = switch (view.purpose) {
      PaymentPurpose.postingDeposit => l.guestPayPurposeDeposit,
      PaymentPurpose.dealBalance => l.guestPayPurposeDelivery,
      PaymentPurpose.boost => l.guestPayPurposeBoost,
      PaymentPurpose.unknown => l.guestPurposeOther,
    };

    return Form(
      key: formKey,
      child: ListView(
        padding: AppScrollPadding.pageWithFooter(context),
        children: [
          if (amount != null)
            AppCard(
              child: PaymentAmountHero(
                amount: amount,
                label: purpose,
                caption: view.expiresAt == null
                    ? null
                    : l.guestPayExpiresAt(
                        LocaleFormats.dateTime(locale, view.expiresAt!),
                      ),
              ),
            ),
          const SizedBox(height: AppSpace.lg),
          Text(
            l.guestPayExplainer,
            style: Theme.of(
              context,
            ).textTheme.bodyMedium?.copyWith(color: c.textSecondary),
          ),
          const SizedBox(height: AppSpace.lg),

          if (view.receiptEmailRequired) ...[
            AppTextField(
              label: l.guestPayPayerEmail,
              controller: email,
              helper: l.guestPayPayerEmailHelp,
              isRequired: true,
              keyboardType: TextInputType.emailAddress,
              textInputAction: TextInputAction.done,
              autofillHints: const [AutofillHints.email],
              validator: Validators.of(context).email,
              prefixIcon: Icons.alternate_email_rounded,
            ),
            const SizedBox(height: AppSpace.lg),
          ],

          SectionHeader(title: l.paymentChooseProvider),
          for (final option in view.providers) ...[
            _ProviderTile(
              option: option,
              localCard:
                  option.provider == PaymentProviderId.stripe &&
                  paymentMoney.isLocal,
              selected: option.provider == selected,
              onTap: () => onSelect(option.provider),
            ),
            const SizedBox(height: AppSpace.md),
          ],
          if (paymentMoney.hasNotice) ...[
            PaymentMoneyNotice(mode: paymentMoney),
            const SizedBox(height: AppSpace.md),
          ],

          // The server records the 18-or-older declaration and this version
          // of the Terms for the payer of this link.
          TermsCheckTile(value: acceptedTerms, onChanged: onTermsChanged),
          const SizedBox(height: AppSpace.sm),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              ExcludeSemantics(
                child: Padding(
                  padding: const EdgeInsets.only(top: AppSpace.xs),
                  child: Icon(
                    Icons.lock_outline_rounded,
                    size: AppIconSize.small,
                    color: c.textTertiary,
                  ),
                ),
              ),
              const SizedBox(width: AppSpace.sm),
              Expanded(
                child: Text(
                  l.guestPayHandoff,
                  style: Theme.of(
                    context,
                  ).textTheme.bodySmall?.copyWith(color: c.textTertiary),
                ),
              ),
            ],
          ),
          const SizedBox(height: AppSpace.md),
          Text(
            l.guestPayWarning,
            style: Theme.of(
              context,
            ).textTheme.bodySmall?.copyWith(color: c.textSecondary),
          ),
        ],
      ),
    );
  }
}

class _ProviderTile extends StatelessWidget {
  const _ProviderTile({
    required this.option,
    required this.selected,
    required this.onTap,
    this.localCard = false,
  });

  final ProviderOption option;
  final bool localCard;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final l = L.of(context);
    final c = context.colors;

    final (label, subtitle, icon) = switch (option.provider) {
      PaymentProviderId.chargily => (
        l.paymentProviderChargily,
        l.paymentProviderChargilySubtitle,
        Icons.account_balance_rounded,
      ),
      _ => (
        localCard ? l.paymentProviderCard : l.paymentProviderStripe,
        l.paymentProviderStripeSubtitle,
        Icons.credit_card_rounded,
      ),
    };
    // The rail's own charge, in the rail's own currency. The hero above shows
    // the canonical euro obligation; these are not always the same number, and
    // a payer about to enter a card needs to see the one that will be debited.
    final charge = option.settlementAmount;

    return Semantics(
      button: true,
      selected: selected,
      label: charge == null
          ? label
          : l.a11yPaymentRailCharge(
              label,
              charge.textFor(context, MoneySide.pays),
            ),
      hint: selected ? l.a11ySelected : l.a11yNotSelected,
      onTap: onTap,
      child: ExcludeSemantics(
        child: AppCard(
          onTap: onTap,
          accent: selected ? StatusTone.progress : null,
          child: Row(
            children: [
              Icon(icon, size: AppIconSize.large, color: c.textSecondary),
              const SizedBox(width: AppSpace.lg),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.baseline,
                      textBaseline: TextBaseline.alphabetic,
                      children: [
                        Expanded(
                          child: Text(
                            label,
                            style: Theme.of(context).textTheme.titleSmall,
                          ),
                        ),
                        if (charge != null) ...[
                          const SizedBox(width: AppSpace.sm),
                          MoneyText(
                            charge,
                            side: MoneySide.pays,
                            style: Theme.of(context).textTheme.titleSmall
                                ?.copyWith(fontWeight: FontWeight.w600),
                          ),
                        ],
                      ],
                    ),
                    const SizedBox(height: AppSpace.xs),
                    Text(
                      subtitle,
                      style: Theme.of(
                        context,
                      ).textTheme.bodySmall?.copyWith(color: c.textSecondary),
                    ),
                  ],
                ),
              ),
              Icon(
                selected
                    ? Icons.radio_button_checked_rounded
                    : Icons.radio_button_unchecked_rounded,
                size: AppIconSize.medium,
                color: selected ? c.brandInk : c.hairlineStrong,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// After the payer has been sent to the provider.
///
/// It says what is true — the payment is being finished on the provider's
/// page, which shows the outcome, and the Sender sees it in ShipTrip — and
/// claims nothing. J3 said "The payment is confirmed" here, beside "a redirect
/// is not proof"; this surface cannot check, so it no longer says either
/// (J7D). The provider returns the payer to ShipTrip's own result page, which
/// reads the server's state.
class _AfterHandoff extends StatelessWidget {
  const _AfterHandoff({required this.view});

  final GuestPaymentView view;

  @override
  Widget build(BuildContext context) {
    final l = L.of(context);
    return ListView(
      padding: AppScrollPadding.page(context),
      children: [
        AppEmptyState(
          title: l.guestPayHandoffTitle,
          body: l.guestPayHandoffBody,
          icon: Icons.open_in_new_rounded,
        ),
      ],
    );
  }
}
