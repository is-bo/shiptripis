/// Paying somebody else's delivery, from a link.
///
/// This is the only anonymous screen in the app, and it matches the approved
/// guest web page (`templates/payments/guest.html`, `apps/finance/guest_web.py`).
/// It runs entirely outside the session — no auth header, no account, no shell.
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
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../app/local_currency.dart';
import '../../core/api/api_exception.dart';
import '../../core/api/error_codes.dart';
import '../../core/money/local_prices.dart';
import '../../core/time/clock.dart';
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

  PaymentProviderId? _effectiveSelected(GuestPaymentView? view) {
    if (view == null) return null;
    if (view.providers.length == 1) return view.providers.single.provider;
    return _selected;
  }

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
    final provider = _effectiveSelected(view);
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
    final now = ref.watch(clockProvider)();
    final data = view.value;
    final state = data?.checkoutState;
    final selected = _effectiveSelected(data);
    final picked = data?.providers.any((p) => p.provider == selected) ?? false;
    final byCard = selected != null
        ? selected == PaymentProviderId.stripe
        : (data?.providers.any((p) => p.provider == PaymentProviderId.stripe) ??
              false);
    final paymentMoney = PaymentMoney.of(ref, byCard: byCard);
    final waiting = state == GuestCheckoutState.inProgress;
    final showPayForm =
        state == GuestCheckoutState.ready &&
        !_handedOff &&
        (data?.providers.isNotEmpty ?? false);
    final canShowFooter =
        waiting ||
        (state == GuestCheckoutState.ready &&
            (_handedOff || view.hasError || data!.providers.isNotEmpty));

    return DismissKeyboardOnTap(
      child: AppScaffold(
        topBar: AppTopBar(
          title: l.guestPayTitle,
          showTitle: !showPayForm,
          showBack: Navigator.of(context).canPop(),
        ),
        body: AsyncView<GuestPaymentView>(
          value: view,
          onRetry: _checkAgain,
          loading: () => const Padding(
            padding: EdgeInsets.all(AppSpace.gutter),
            child: SkeletonDetail(),
          ),
          data: (loaded) {
            final content = switch (loaded.checkoutState) {
              GuestCheckoutState.paid => _status(
                title: l.guestPayPaidTitle,
                body: l.guestPayPaidBody,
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
                    ? const _AfterHandoff()
                    : PaymentMoneyScope(
                        mode: paymentMoney,
                        child: _PayForm(
                          formKey: _formKey,
                          email: _email,
                          view: loaded,
                          now: now,
                          paymentMoney: paymentMoney,
                          selected: selected,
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
                label: l.paymentCheckAgain,
                icon: Icons.refresh_rounded,
                variant: AppButtonVariant.secondary,
                isLoading: view.isLoading,
                onPressed: view.isLoading ? null : _checkAgain,
              )
            : Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  AppButton(
                    label: _payLabel(context, l, data, selected, paymentMoney),
                    icon: Icons.lock_outline_rounded,
                    isLoading: _busy,
                    onPressed:
                        _busy || view.isLoading || !picked || !_acceptedTerms
                        ? null
                        : _pay,
                  ),
                  const SizedBox(height: AppSpace.sm),
                  Text(
                    l.guestPayHandoff,
                    textAlign: TextAlign.center,
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: context.colors.textTertiary,
                    ),
                  ),
                ],
              ),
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

/// Same wording as `guest_web.py:_duration`, using ICU plurals.
String _validForDuration(L l, DateTime expiresAt, DateTime now) {
  final hours = (expiresAt.difference(now).inSeconds / 3600).ceil();
  if (hours < 1) return l.guestPayLessThanHour;
  if (hours < 24) return l.guestPayHours(hours);
  final days = (hours / 24).round();
  return l.guestPayDays(days < 1 ? 1 : days);
}

(String, String, IconData) _providerCopy(L l, PaymentProviderId provider) =>
    switch (provider) {
      PaymentProviderId.chargily => (
        l.paymentProviderChargily,
        l.paymentProviderChargilySubtitle,
        Icons.account_balance_rounded,
      ),
      _ => (
        l.paymentProviderCard,
        l.paymentProviderStripeSubtitle,
        Icons.credit_card_outlined,
      ),
    };

class _PayForm extends StatelessWidget {
  const _PayForm({
    required this.formKey,
    required this.email,
    required this.view,
    required this.now,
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
  final DateTime now;
  final PaymentMoney paymentMoney;
  final PaymentProviderId? selected;
  final bool acceptedTerms;
  final ValueChanged<PaymentProviderId> onSelect;
  final VoidCallback onRefresh;
  final ValueChanged<bool> onTermsChanged;

  @override
  Widget build(BuildContext context) {
    final l = L.of(context);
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

    final purpose = switch (view.purpose) {
      PaymentPurpose.postingDeposit => l.guestPayPurposeDeposit,
      PaymentPurpose.dealBalance => l.guestPayPurposeDelivery,
      PaymentPurpose.boost => l.guestPayPurposeBoost,
      PaymentPurpose.unknown => l.guestPurposeOther,
    };

    return Form(
      key: formKey,
      child: ListView(
        padding: AppScrollPadding.pageWithFooter(context, top: AppSpace.xs),
        children: [
          if (amount != null)
            PaymentAmountHero(
              amount: amount,
              label: l.guestPayAsked,
              caption: purpose,
            ),
          if (view.providers.length == 1) ...[
            const SizedBox(height: AppSpace.lg),
            _SingleProviderRow(option: view.providers.single),
          ] else ...[
            SectionHeader(title: l.guestPayWith),
            for (final option in view.providers) ...[
              _ProviderTile(
                option: option,
                selected: option.provider == selected,
                onTap: () => onSelect(option.provider),
              ),
              const SizedBox(height: AppSpace.md),
            ],
          ],
          const SizedBox(height: AppSpace.lg),

          if (view.receiptEmailRequired) ...[
            AppTextField(
              label: l.guestPayPayerEmail,
              controller: email,
              hint: 'name@example.com',
              helper: l.guestPayPayerEmailHelp,
              isRequired: true,
              starred: false,
              keyboardType: TextInputType.emailAddress,
              textInputAction: TextInputAction.done,
              autofillHints: const [AutofillHints.email],
              validator: Validators.of(context).email,
            ),
            const SizedBox(height: AppSpace.md),
          ] else ...[
            HintLine(text: l.guestPayNoAccount),
            const SizedBox(height: AppSpace.md),
          ],

          // The server records the 18-or-older declaration and this version
          // of the Terms for the payer of this link. Both links stay visible.
          TermsCheckTile(value: acceptedTerms, onChanged: onTermsChanged),

          if (paymentMoney.hasNotice) PaymentMoneyNotice(mode: paymentMoney),

          if (view.expiresAt != null) ...[
            const SizedBox(height: AppSpace.md),
            HintLine(
              icon: Icons.schedule_rounded,
              text: l.guestPayValidFor(
                _validForDuration(l, view.expiresAt!, now),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// One usable rail: a plain row, already chosen, no round mark.
class _SingleProviderRow extends StatelessWidget {
  const _SingleProviderRow({required this.option});

  final ProviderOption option;

  @override
  Widget build(BuildContext context) {
    final l = L.of(context);
    final (label, subtitle, icon) = _providerCopy(l, option.provider);
    final charge = option.settlementAmount;
    return AppRowCard(
      children: [
        AppRow(
          icon: icon,
          title: label,
          subtitle: subtitle,
          trailing: charge == null
              ? null
              : MoneyText(
                  charge,
                  side: MoneySide.pays,
                  style: Theme.of(
                    context,
                  ).textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w600),
                ),
        ),
      ],
    );
  }
}

class _ProviderTile extends StatelessWidget {
  const _ProviderTile({
    required this.option,
    required this.selected,
    required this.onTap,
  });

  final ProviderOption option;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final l = L.of(context);
    final c = context.colors;
    final (label, subtitle, icon) = _providerCopy(l, option.provider);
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
class _AfterHandoff extends StatelessWidget {
  const _AfterHandoff();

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
