/// Payout methods management screen.
///
/// Gives travelers full visibility and control over their payout rails
/// (Stripe Connect for EUR, CCP/RIP for DZD) and their payout preference.
///
/// Adheres strictly to the H6A contract:
/// - Never calculates readiness or eligibility client-side.
/// - Dynamic actions driven entirely by server `available_actions`.
/// - Re-checks Stripe readiness on return from Wassla's payout setup page.
library;

import 'package:flutter/foundation.dart' show defaultTargetPlatform;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../app/app_state.dart';
import '../../app/router.dart';
import '../../core/api/api_exception.dart';
import '../../core/api/error_codes.dart';
import '../../core/money/local_prices.dart';
import '../../core/session/session.dart';
import '../../core/format/locale_formats.dart';
import '../../data/repositories.dart';
import '../../design/components/feedback.dart';
import '../../design/components/navigation.dart';
import '../../design/components/place.dart';
import '../../design/components/primitives.dart';
import '../../design/components/status.dart';
import '../../design/layout/app_scaffold.dart';
import '../../design/tokens.dart';
import '../../design/typography.dart';
import '../../domain/payout.dart';
import '../../l10n/app_localizations.dart';
import '../common/payment_page.dart';
import '../common/status_copy.dart';
import '../auth/email_gate.dart';
import 'payouts_screen.dart' show dinarsOwed, moneyWaitingForAccount;

class PayoutMethodsScreen extends ConsumerStatefulWidget {
  const PayoutMethodsScreen({super.key, this.focus});

  final PayoutRail? focus;

  @override
  ConsumerState<PayoutMethodsScreen> createState() =>
      _PayoutMethodsScreenState();
}

class _PayoutMethodsScreenState extends ConsumerState<PayoutMethodsScreen>
    with WidgetsBindingObserver {
  AccountSession? _hostedSession;

  /// The action running now: only its own button shows loading.
  Object? _busyAction;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final session = _hostedSession;
    if (state != AppLifecycleState.resumed || session == null) return;
    _hostedSession = null;
    if (mounted && _ownsSession(session)) _refreshFromStripe(session);
  }

  bool _ownsSession(AccountSession session) =>
      ref.read(accountSessionProvider) == session;

  Future<void> _refreshFromStripe(AccountSession session) async {
    try {
      await ref.read(paymentRepositoryProvider).refreshStripeReadiness();
    } on Object catch (error) {
      if (mounted && _ownsSession(session)) AppSnack.failure(context, error);
    } finally {
      if (mounted && _ownsSession(session)) {
        ref.invalidate(payoutMethodsProvider);
      }
    }
  }

  List<String> _eurCountries(EurPayoutMethod? eur) {
    if (eur == null) return const [];
    return {
      ...eur.supportedCountries,
      ...eur.manualCountries,
    }.toList(growable: false);
  }

  bool _isManualCountry(EurPayoutMethod? eur, String? country) {
    if (eur == null || country == null) return false;
    return eur.manualCountries.contains(country) &&
        !eur.supportedCountries.contains(country);
  }

  /// The saved country while it is open, else the one the traveler picks.
  Future<String?> _legalCountry(EurPayoutMethod? eur) async {
    final existing = eur?.country;
    if (existing != null &&
        eur!.countrySupported == true &&
        _eurCountries(eur).contains(existing)) {
      return existing;
    }
    return _askCountry(eur);
  }

  Future<String?> _askCountry(EurPayoutMethod? eur) async {
    final countries = _eurCountries(eur);
    if (countries.isEmpty) return null;
    final l = L.of(context);
    return showDialog<String>(
      context: context,
      builder: (ctx) => SimpleDialog(
        title: Text(l.payoutLegalCountryTitle),
        children: [
          Padding(
            padding: const EdgeInsets.all(AppSpace.md),
            child: Text(l.payoutLegalCountryBody),
          ),
          for (final country in countries)
            SimpleDialogOption(
              padding: const EdgeInsets.symmetric(
                horizontal: AppSpace.lg,
                vertical: AppSpace.lg,
              ),
              onPressed: () => Navigator.of(ctx).pop(country),
              child: Text(countryDisplayName(l, country)),
            ),
          SimpleDialogOption(
            padding: const EdgeInsets.symmetric(
              horizontal: AppSpace.lg,
              vertical: AppSpace.lg,
            ),
            onPressed: () => Navigator.of(ctx).pop(),
            child: Text(l.actionCancel),
          ),
        ],
      ),
    );
  }

  Future<void> _run(
    Object key,
    Future<void> Function(PaymentRepository, AccountSession) action,
  ) async {
    final session = ref.read(accountSessionProvider);
    // One action at a time, and none on a summary still being re-read.
    if (_busyAction != null ||
        ref.read(payoutMethodsProvider).isLoading ||
        session == null) {
      return;
    }
    setState(() => _busyAction = key);
    try {
      await action(ref.read(paymentRepositoryProvider), session);
    } on Object catch (error) {
      if (!mounted || !_ownsSession(session)) return;
      ref.invalidate(payoutMethodsProvider);
      if (await handleEmailVerificationRequired(
        context,
        error,
        onConfirmed: () => ref.invalidate(payoutMethodsProvider),
      )) {
        return;
      }
      if (!mounted || !_ownsSession(session)) return;
      if (error is ApiException &&
          (error.code == ApiErrorCode.payoutProfileInvalid ||
              error.code == const ApiErrorCode('payout_preference_changed'))) {
        AppSnack.info(context, L.of(context).payoutRevisionChanged);
      } else {
        AppSnack.failure(context, error);
      }
    } finally {
      if (mounted) setState(() => _busyAction = null);
    }
  }

  Future<void> _choose(PayoutMethodsSummary shown, PayoutPreference choice) =>
      _run(choice, (repo, session) async {
        if (!shown.canChoose(choice)) return;
        final country = choice == PayoutPreference.dzdOnly
            ? null
            : await _legalCountry(shown.eur);
        if (!mounted ||
            !_ownsSession(session) ||
            (choice != PayoutPreference.dzdOnly && country == null)) {
          return;
        }
        await _savePreference(repo, shown, choice, country);
        if (mounted && _ownsSession(session)) {
          ref.invalidate(payoutMethodsProvider);
          if (_isManualCountry(shown.eur, country)) {
            await context.pushNamed(Routes.eurManualProfileSetup);
          }
        }
      });

  Future<PayoutMethodsSummary> _savePreference(
    PaymentRepository repo,
    PayoutMethodsSummary shown,
    PayoutPreference choice,
    String? country,
  ) => repo.updatePayoutPreference(
    preference: choice,
    eurRevision: shown.revisionFor('EUR'),
    dzdRevision: shown.revisionFor('DZD'),
    country: country,
  );

  Future<void> _handleEurAction(
    PayoutMethodsSummary shown,
    String action,
  ) => _run(action, (repo, session) async {
    final eur = shown.eur;
    if (!shown.setupAvailable || eur == null || !eur.can(action)) return;
    switch (action) {
      // No account exists yet, so the country is asked each time: it decides
      // between Stripe on the web and the bank form in the app.
      case 'configure_eur':
      case 'configure_eur_manual':
        final choice = _eurChoice(shown);
        final country = await _askCountry(eur);
        if (!mounted || !_ownsSession(session) || country == null) return;
        if (shown.preference != choice ||
            eur.countrySupported != true ||
            eur.country != country) {
          if (!shown.canChoose(choice)) return;
          await _savePreference(repo, shown, choice, country);
          if (!mounted || !_ownsSession(session)) return;
          ref.invalidate(payoutMethodsProvider);
        }
        if (_isManualCountry(eur, country)) {
          await context.pushNamed(Routes.eurManualProfileSetup);
          return;
        }
        final result = await repo.startStripeOnboarding(country: country);
        if (mounted && _ownsSession(session)) {
          await _openStripe(result.onboardingUrl, session);
        }
      case 'replace_eur_manual_profile':
        await context.pushNamed(Routes.eurManualProfileSetup);
      case 'resume_eur_setup':
      case 'manage_eur':
        final result = await repo.startStripeOnboarding();
        if (mounted && _ownsSession(session)) {
          await _openStripe(result.onboardingUrl, session);
        }
      case 'refresh':
        await _refreshFromStripe(session);
    }
  });

  Future<void> _openStripe(String url, AccountSession session) async {
    final uri = Uri.tryParse(url);
    if (uri == null || uri.scheme != 'https' || uri.host.isEmpty) {
      AppSnack.failure(context, L.of(context).payoutOpenStripeError);
      return;
    }
    _hostedSession = session;
    // Opens over the app on Android; on iPhone it opens in Safari.
    final opened = defaultTargetPlatform == TargetPlatform.android
        ? await openPaymentPage(uri)
        : await launchUrl(uri, mode: LaunchMode.externalApplication);
    if (!opened && mounted && _ownsSession(session)) {
      _hostedSession = null;
      AppSnack.failure(context, L.of(context).payoutOpenStripeError);
    }
  }

  Future<void> _verifyEmail() async {
    final session = ref.read(accountSessionProvider);
    if (session == null) return;
    final confirmed = await openVerifyEmail(context);
    if (confirmed && mounted && _ownsSession(session)) {
      ref.invalidate(payoutMethodsProvider);
    }
  }

  bool _canConfigureEur(PayoutMethodsSummary summary) {
    final choice = _eurChoice(summary);
    return (summary.preference == choice &&
            summary.eur?.countrySupported == true) ||
        summary.canChoose(choice);
  }

  /// Dinars show while senders can pay in them, and to a traveler who is still
  /// owed some.
  bool _showsDinars(PayoutMethodsSummary summary, PayoutHistory? history) =>
      summary.dzd != null &&
      (summary.dzd!.supported ||
          widget.focus == PayoutRail.manualDzd ||
          dinarsOwed(history));

  /// The one account to add now, of the actions the server offers: the one
  /// this page was opened for, then one that money waits for, then one the
  /// traveler chose to be paid with.
  String? _mainAction(PayoutMethodsSummary summary, PayoutHistory? history) {
    if (!summary.setupAvailable) return null;
    final eur = summary.eur;
    final needsInfo = eur != null && _showRequirements(eur);
    final startEur = eur == null
        ? null
        : _mustChooseEur(summary)
        ? _chooseEur
        : [
            if (_canConfigureEur(summary)) ...[
              'configure_eur',
              'configure_eur_manual',
            ],
            'resume_eur_setup',
            if (needsInfo) 'manage_eur',
          ].where(eur.can).firstOrNull;
    final startDzd =
        _showsDinars(summary, history) && summary.dzd!.can('configure_dzd')
        ? 'configure_dzd'
        : null;
    // With dinars off, a saved dinar choice no longer rules euros out.
    final dinarsOnly =
        summary.preference == PayoutPreference.dzdOnly &&
        summary.dzd?.supported == true;
    return switch (widget.focus) {
          PayoutRail.manualDzd => startDzd,
          PayoutRail.stripeEur || PayoutRail.manualEur => startEur,
          _ => null,
        } ??
        (moneyWaitingForAccount(history, 'DZD') == null ? null : startDzd) ??
        (moneyWaitingForAccount(history, 'EUR') == null ? null : startEur) ??
        (needsInfo ? startEur : null) ??
        (dinarsOnly ? null : startEur) ??
        (_wantsDzd(summary) ? startDzd : null);
  }

  @override
  Widget build(BuildContext context) {
    final l = L.of(context);
    final summaryAsync = ref.watch(payoutMethodsProvider);
    final busy = summaryAsync.hasError;
    // Only to say that money is waiting for an account; the page works
    // without it.
    final history = ref.watch(payoutHistoryProvider).value;
    final shown = summaryAsync.value;
    final main = shown == null ? null : _mainAction(shown, history);
    final past = AppButton(
      label: l.payoutViewHistoryAction,
      variant: AppButtonVariant.tertiary,
      onPressed: () => context.pushNamed(Routes.profilePayouts),
    );

    return AppScaffold(
      topBar: AppTopBar(title: l.payoutMethodsTitle, showBack: true),
      footer: main == null
          ? null
          : Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                AppButton(
                  label: main == _chooseEur && _hasEurAccount(shown!.eur!)
                      ? l.payoutActionUseEur
                      : _startLabel(
                          l,
                          main,
                          needsInfo:
                              shown?.eur != null &&
                              _showRequirements(shown!.eur!),
                        ),
                  isLoading:
                      _busyAction ==
                      (main == _chooseEur ? PayoutPreference.eurOnly : main),
                  onPressed: busy
                      ? null
                      : main == _chooseEur
                      ? () => _choose(shown!, PayoutPreference.eurOnly)
                      : main != 'configure_dzd'
                      ? () => _handleEurAction(shown!, main)
                      : () {
                          if (_busyAction == null) {
                            context.pushNamed(Routes.dzdProfileSetup);
                          }
                        },
                ),
                past,
              ],
            ),
      body: RefreshIndicator(
        onRefresh: () async => ref.invalidate(payoutMethodsProvider),
        child: AsyncView<PayoutMethodsSummary>(
          value: summaryAsync,
          onRetry: () => ref.invalidate(payoutMethodsProvider),
          loading: () => ListView(
            padding: AppScrollPadding.page(context),
            children: const [SkeletonCardList()],
          ),
          data: (summary) {
            final setupReason = summary.setupAvailable
                ? null
                : payoutSetupReasonLabel(
                        context,
                        summary.setupUnavailableReason,
                      ) ??
                      l.payoutSetupUnavailable;
            final verify =
                summary.setupUnavailableReason == 'email_verification_required';
            final eur = summary.eur;
            final wantsDzd = _wantsDzd(summary);
            final showsDinars = _showsDinars(summary, history);
            final keepsEur = summary.preference == PayoutPreference.eurOnly;
            final dzdChoice = keepsEur
                ? PayoutPreference.both
                : PayoutPreference.dzdOnly;
            final eurCard = eur == null
                ? null
                : _EurCard(
                    eur: eur,
                    isBusy: busy || !summary.setupAvailable,
                    busyAction: _busyAction,
                    setupAvailable: summary.setupAvailable,
                    canConfigure: _canConfigureEur(summary),
                    onlyAccount: !showsDinars,
                    startOpen:
                        widget.focus == PayoutRail.stripeEur ||
                        widget.focus == PayoutRail.manualEur,
                    footerAction: main,
                    onAction: (action) => _handleEurAction(summary, action),
                  );
            final dzd = summary.dzd;
            final dzdCard = dzd == null || !showsDinars
                ? null
                : _DzdCard(
                    dzd: dzd,
                    setupAvailable: summary.setupAvailable,
                    isBusy: busy || !summary.setupAvailable,
                    actionRunning: _busyAction != null,
                    consentLoading: _busyAction == dzdChoice,
                    keepsEur: keepsEur,
                    startOpen: widget.focus == PayoutRail.manualDzd,
                    inFooter: main == 'configure_dzd',
                    onConsent:
                        !wantsDzd &&
                            dzd.profile != null &&
                            summary.canChoose(dzdChoice)
                        ? () => _choose(summary, dzdChoice)
                        : null,
                  );
            final dzdFirst = widget.focus == PayoutRail.manualDzd;
            return ListView(
              padding: main == null
                  ? AppScrollPadding.page(context)
                  : AppScrollPadding.pageWithFooter(context),
              physics: const AlwaysScrollableScrollPhysics(),
              children: [
                if (summaryAsync.hasError) ...[
                  InfoNotice(
                    message: describeFailure(context, summaryAsync.error).body,
                    actionLabel: l.actionRetry,
                    onAction: () => ref.invalidate(payoutMethodsProvider),
                  ),
                  const SizedBox(height: AppSpace.lg),
                ],
                if (setupReason != null) ...[
                  InfoNotice(
                    message: setupReason,
                    tone: StatusTone.waiting,
                    icon: Icons.info_outline_rounded,
                    actionLabel: verify ? l.payoutSetupVerifyEmail : null,
                    onAction: verify ? _verifyEmail : null,
                  ),
                  const SizedBox(height: AppSpace.lg),
                ],
                for (final card
                    in dzdFirst ? [dzdCard, eurCard] : [eurCard, dzdCard])
                  if (card != null) ...[
                    card,
                    const SizedBox(height: AppSpace.md),
                  ],
                for (final (currency, tip) in [
                  ('DZD', l.payoutMoneyWaitingCcp),
                  ('EUR', l.payoutMoneyWaitingEur),
                ])
                  if (moneyWaitingForAccount(history, currency)
                      case final money?) ...[
                    InfoNotice(
                      title: l.payoutMoneyWaiting(
                        money.textFor(context, MoneySide.earns),
                      ),
                      message: tip,
                      tone: StatusTone.action,
                      icon: Icons.payments_outlined,
                    ),
                    const SizedBox(height: AppSpace.md),
                  ],
                if (dzd?.supported == true) ...[
                  const SizedBox(height: AppSpace.md),
                  _PreferenceCard(
                    summary: summary,
                    isBusy: busy,
                    onSelect: (choice) => _choose(summary, choice),
                  ),
                ],
                if (main == null) ...[
                  const SizedBox(height: AppSpace.sm),
                  past,
                ],
              ],
            );
          },
        ),
      ),
    );
  }
}

/// Saves euros as the way to be paid: the page's own step, not a server action.
const _chooseEur = 'choose_eur';

/// With dinars off there is no currency to pick, so a traveler who had not
/// picked euros needs this step, unless adding the account already takes it.
bool _mustChooseEur(PayoutMethodsSummary summary) =>
    summary.dzd?.supported != true &&
    summary.preference != PayoutPreference.eurOnly &&
    summary.preference != PayoutPreference.both &&
    summary.canChoose(PayoutPreference.eurOnly) &&
    summary.eur?.can('configure_eur') != true &&
    summary.eur?.can('configure_eur_manual') != true;

bool _hasEurAccount(EurPayoutMethod eur) =>
    eur.accountCountry != null || eur.profile != null;

bool _showRequirements(EurPayoutMethod eur) =>
    !eur.isManual && eur.requirements.hasItems;

String? _requirementsAction(EurPayoutMethod eur) {
  if (eur.can('resume_eur_setup')) return 'resume_eur_setup';
  if (eur.can('manage_eur')) return 'manage_eur';
  return null;
}

bool _wantsDzd(PayoutMethodsSummary summary) =>
    summary.preference == PayoutPreference.dzdOnly ||
    summary.preference == PayoutPreference.both;

String _startLabel(L l, String action, {bool needsInfo = false}) {
  if (needsInfo && (action == 'resume_eur_setup' || action == 'manage_eur')) {
    return l.payoutActionAddMissingInfo;
  }
  return switch (action) {
    'configure_dzd' => l.payoutActionSetupDzd,
    'configure_eur_manual' => l.payoutActionSetupEurManual,
    'resume_eur_setup' => l.payoutActionResumeEur,
    _ => l.payoutActionSetupEur,
  };
}

String _requirementItemLabel(
  L l,
  PayoutRequirementItemCode code,
) => switch (code) {
  PayoutRequirementItemCode.name => l.payoutReqItemName,
  PayoutRequirementItemCode.birthDate => l.payoutReqItemBirthDate,
  PayoutRequirementItemCode.address => l.payoutReqItemAddress,
  PayoutRequirementItemCode.phone => l.payoutReqItemPhone,
  PayoutRequirementItemCode.email => l.payoutReqItemEmail,
  PayoutRequirementItemCode.idNumber => l.payoutReqItemIdNumber,
  PayoutRequirementItemCode.idDocument => l.payoutReqItemIdDocument,
  PayoutRequirementItemCode.addressDocument => l.payoutReqItemAddressDocument,
  PayoutRequirementItemCode.selfieCheck => l.payoutReqItemSelfieCheck,
  PayoutRequirementItemCode.bankAccount => l.payoutReqItemBankAccount,
  PayoutRequirementItemCode.agreement => l.payoutReqItemAgreement,
  PayoutRequirementItemCode.businessDetails => l.payoutReqItemBusinessDetails,
  PayoutRequirementItemCode.other => l.payoutReqItemOther,
};

String _requirementProblemLabel(L l, PayoutRequirementProblemCode code) =>
    switch (code) {
      PayoutRequirementProblemCode.unreadable => l.payoutReqProblemUnreadable,
      PayoutRequirementProblemCode.expired => l.payoutReqProblemExpired,
      PayoutRequirementProblemCode.doesNotMatch =>
        l.payoutReqProblemDoesNotMatch,
      PayoutRequirementProblemCode.missing => l.payoutReqProblemMissing,
      PayoutRequirementProblemCode.notAccepted => l.payoutReqProblemNotAccepted,
      PayoutRequirementProblemCode.other => l.payoutReqProblemOther,
    };

// A saved dinar choice that the server no longer offers cannot be kept, so
// euro setup then saves euros alone rather than a choice it would refuse.
PayoutPreference _eurChoice(PayoutMethodsSummary summary) =>
    summary.dzd?.supported == true &&
        (summary.preference == PayoutPreference.dzdOnly ||
            summary.preference == PayoutPreference.both)
    ? PayoutPreference.both
    : PayoutPreference.eurOnly;

String _preferenceLabel(L l, PayoutPreference choice) => switch (choice) {
  PayoutPreference.eurOnly => l.payoutPreferenceEurOnly,
  PayoutPreference.dzdOnly => l.payoutPreferenceDzdOnly,
  PayoutPreference.both => l.payoutPreferenceBoth,
  PayoutPreference.unknown => l.payoutPreferenceUnavailable,
};

class _PreferenceCard extends StatelessWidget {
  const _PreferenceCard({
    required this.summary,
    required this.isBusy,
    required this.onSelect,
  });

  final PayoutMethodsSummary summary;
  final bool isBusy;
  final ValueChanged<PayoutPreference> onSelect;

  @override
  Widget build(BuildContext context) {
    final l = L.of(context);
    final text = Theme.of(context).textTheme;
    final c = context.colors;
    final current = summary.preference;
    final options = [
      for (final option in [
        PayoutPreference.eurOnly,
        PayoutPreference.dzdOnly,
        PayoutPreference.both,
      ])
        if (summary.canChoose(option) || option == current) option,
    ];
    return AppCard(
      child: RadioGroup<PayoutPreference>(
        groupValue: current,
        onChanged: (choice) {
          if (choice != null && choice != current) onSelect(choice);
        },
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(l.payoutPreferenceTitle, style: text.titleSmall),
            const SizedBox(height: AppSpace.xs),
            Text(
              l.payoutPreferenceScopeNote,
              style: text.bodySmall?.copyWith(color: c.textSecondary),
            ),
            if (options.isEmpty && summary.setupAvailable) ...[
              const SizedBox(height: AppSpace.sm),
              Text(l.payoutPreferenceUnavailable),
            ],
            for (final option in options) ...[
              const SizedBox(height: AppSpace.xs),
              Material(
                type: MaterialType.transparency,
                child: RadioListTile<PayoutPreference>(
                  contentPadding: EdgeInsets.zero,
                  title: Text(_preferenceLabel(l, option)),
                  subtitle: !summary.canChoose(option)
                      ? Text(l.payoutPreferenceUnavailable)
                      : option == PayoutPreference.both
                      ? Text(l.payoutPreferenceBothExplainer)
                      : null,
                  enabled: !isBusy && summary.canChoose(option),
                  value: option,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _EurCard extends StatelessWidget {
  const _EurCard({
    required this.eur,
    required this.isBusy,
    required this.busyAction,
    required this.setupAvailable,
    required this.canConfigure,
    required this.onlyAccount,
    required this.startOpen,
    required this.footerAction,
    required this.onAction,
  });

  final EurPayoutMethod eur;
  final bool isBusy;
  final Object? busyAction;
  final bool setupAvailable;
  final bool canConfigure;

  /// No dinar account beside it, so its currency is not worth naming.
  final bool onlyAccount;
  final bool startOpen;

  /// The action that is this page's main button, and so not repeated here.
  final String? footerAction;
  final ValueChanged<String> onAction;

  @override
  Widget build(BuildContext context) {
    final l = L.of(context);
    final text = Theme.of(context).textTheme;
    final c = context.colors;
    final showRequirements = _showRequirements(eur);
    final stateCopy =
        showRequirements && eur.state == EurPayoutState.setupRequired
        ? eurMethodStateCopy(context, EurPayoutState.needsAttention)
        : eurMethodStateCopy(context, eur.state);
    final unavailable = setupAvailable
        ? payoutSetupReasonLabel(context, eur.unavailableReason)
        : null;
    final profile = eur.profile;

    final explainer = eur.isManual
        ? switch (eur.state) {
            EurPayoutState.notConfigured => l.payoutEurManualNotConfiguredBody,
            EurPayoutState.setupRequired => l.payoutEurManualSetupRequiredBody,
            EurPayoutState.pendingReview ||
            EurPayoutState.pendingVerification =>
              l.payoutEurManualPendingReviewBody,
            EurPayoutState.ready => l.payoutEurManualReadyBody,
            EurPayoutState.needsAttention => switch (profile?.reviewState) {
              'needs_attention' => l.payoutEurManualCorrectionBody,
              'rejected' => l.payoutEurManualRejectedBody,
              _ => l.payoutEurManualNeedsAttentionBody,
            },
            EurPayoutState.inactive => l.payoutEurManualInactiveBody,
            EurPayoutState.unknown => l.stateUnexpectedTitle,
          }
        : switch (eur.state) {
            EurPayoutState.notConfigured => l.payoutEurNotConfiguredBody,
            EurPayoutState.setupRequired => l.payoutEurSetupRequiredBody,
            EurPayoutState.pendingVerification ||
            EurPayoutState.pendingReview => l.payoutEurPendingVerificationBody,
            EurPayoutState.ready => l.payoutEurReadyBody,
            EurPayoutState.needsAttention => l.payoutEurNeedsAttentionBody,
            EurPayoutState.inactive => l.payoutEurNeedsAttentionBody,
            EurPayoutState.unknown => l.stateUnexpectedTitle,
          };

    final country = eur.accountCountry ?? eur.country;
    final way = eur.isManual ? l.payoutEurViaBank : l.payoutEurViaStripe;
    final reqAction = showRequirements ? _requirementsAction(eur) : null;
    final settled =
        eur.state == EurPayoutState.ready &&
        unavailable == null &&
        !showRequirements;

    return _MethodCard(
      settled: settled,
      startOpen: startOpen,
      header: _MethodHeader(
        sign: onlyAccount ? null : '€',
        title: onlyAccount ? l.payoutAccountTitle : l.payoutCurrencyEur,
        // The account's legal country, not a role.
        subtitle: country == null
            ? null
            : onlyAccount && eur.isManual
            ? countryDisplayName(l, country)
            : l.payoutAccountIn(way, countryDisplayName(l, country)),
        state: stateCopy,
      ),
      children: [
        if (!settled && (!showRequirements || unavailable != null)) ...[
          const SizedBox(height: AppSpace.md),
          Text(
            unavailable ?? explainer,
            style: text.bodyMedium?.copyWith(color: c.textSecondary),
          ),
        ],
        if (showRequirements) ...[
          const SizedBox(height: AppSpace.md),
          _requirementsNotice(context, eur.requirements),
        ],

        if (profile != null &&
            profile.ibanLastFour != null &&
            profile.ibanLastFour!.isNotEmpty) ...[
          const SizedBox(height: AppSpace.md),
          DetailRow(
            label: l.payoutEurManualLastFourLabel,
            value: Text(
              '•••• ${profile.ibanLastFour}',
              textDirection: TextDirection.ltr,
              style: text.bodyMedium,
            ),
          ),
        ],
        if (profile?.submittedAt != null) ...[
          const SizedBox(height: AppSpace.xs),
          DetailRow(
            label: l.timelineDone,
            value: Text(
              LocaleFormats.fullDate(
                Localizations.localeOf(context),
                profile!.submittedAt!,
              ),
              style: text.bodySmall?.copyWith(color: c.textTertiary),
            ),
          ),
        ],

        if (setupAvailable && eur.availableActions.isNotEmpty) ...[
          const SizedBox(height: AppSpace.lg),
          for (final action in [
            'configure_eur',
            'configure_eur_manual',
            'resume_eur_setup',
            'manage_eur',
            'replace_eur_manual_profile',
            'refresh',
          ].where(eur.can)) ...[
            if ((action == 'configure_eur' ||
                    action == 'configure_eur_manual') &&
                !canConfigure) ...[
              Text(l.payoutEurChooseBeforeSetup),
              const SizedBox(height: AppSpace.sm),
            ] else if (showRequirements &&
                (action == 'resume_eur_setup' || action == 'manage_eur') &&
                action != reqAction)
              const SizedBox.shrink()
            else if (action != footerAction) ...[
              _buildEurActionButton(
                context,
                action,
                needsInfo: showRequirements,
              ),
              const SizedBox(height: AppSpace.sm),
            ],
          ],
        ],
      ],
    );
  }

  Widget _requirementsNotice(BuildContext context, PayoutRequirements req) {
    final l = L.of(context);
    final locale = Localizations.localeOf(context);
    final itemLines = [
      for (final item in req.items)
        switch (item.problem) {
          final problem? => l.payoutReqItemWithProblem(
            _requirementItemLabel(l, item.code),
            _requirementProblemLabel(l, problem),
          ),
          null => _requirementItemLabel(l, item.code),
        },
    ];
    final deadline = req.deadline;
    final lines = [
      if (req.payoutsPaused) l.payoutReqTitle,
      ...itemLines,
      if (deadline != null && deadline.isAfter(DateTime.now()))
        l.payoutReqBeforeDeadline(LocaleFormats.dayFullMonth(locale, deadline)),
    ];
    return InfoNotice(
      title: req.payoutsPaused ? l.payoutReqPausedNotice : l.payoutReqTitle,
      message: lines.join('\n'),
      tone: req.payoutsPaused ? StatusTone.bad : StatusTone.action,
      icon: req.payoutsPaused
          ? Icons.error_outline_rounded
          : Icons.warning_amber_rounded,
    );
  }

  Widget _buildEurActionButton(
    BuildContext context,
    String action, {
    bool needsInfo = false,
  }) {
    final l = L.of(context);
    final (label, icon, variant) = switch (action) {
      'configure_eur' => (
        _startLabel(l, action),
        Icons.add_link_rounded,
        AppButtonVariant.secondary,
      ),
      'configure_eur_manual' => (
        _startLabel(l, action),
        Icons.account_balance_rounded,
        AppButtonVariant.secondary,
      ),
      'replace_eur_manual_profile' => (
        l.payoutActionReplaceEurManual,
        Icons.edit_note_rounded,
        AppButtonVariant.secondary,
      ),
      'resume_eur_setup' => (
        _startLabel(l, action, needsInfo: needsInfo),
        Icons.play_arrow_rounded,
        AppButtonVariant.secondary,
      ),
      'manage_eur' => (
        needsInfo ? l.payoutActionAddMissingInfo : l.payoutActionManageEur,
        Icons.open_in_new_rounded,
        AppButtonVariant.secondary,
      ),
      'refresh' => (
        l.payoutActionRefresh,
        Icons.refresh_rounded,
        AppButtonVariant.tertiary,
      ),
      _ => throw StateError('Unrecognized EUR payout action'),
    };

    return AppButton(
      label: label,
      variant: variant,
      icon: icon,
      isLoading: busyAction == action,
      onPressed: isBusy ? null : () => onAction(action),
    );
  }
}

/// One way to be paid: the currency, or the bank when it is the only way (no
/// [sign]), then how it arrives and where it stands.
class _MethodHeader extends StatelessWidget {
  const _MethodHeader({
    required this.sign,
    required this.title,
    required this.subtitle,
    required this.state,
  });

  final String? sign;
  final String title;
  final String? subtitle;
  final StatusCopy state;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final text = Theme.of(context).textTheme;
    // "Ready" stands beside the name; a longer state goes under it.
    final roomy = hasRoomBeside(context) && state.label.length <= 11;
    final pill = StatusPill(
      label: state.label,
      tone: state.tone,
      icon: state.icon,
      compact: true,
    );
    return Row(
      children: [
        ExcludeSemantics(
          child: ConstrainedBox(
            constraints: const BoxConstraints(minWidth: 40),
            child: switch (sign) {
              null => Icon(
                Icons.account_balance_outlined,
                color: c.textPrimary,
              ),
              final sign => Text(
                sign,
                textAlign: TextAlign.center,
                style: AppTypography.figure(context, color: c.textPrimary),
              ),
            },
          ),
        ),
        const SizedBox(width: AppSpace.md),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title, style: text.titleSmall),
              if (subtitle case final subtitle?)
                Text(
                  subtitle,
                  style: text.bodyMedium?.copyWith(color: c.textSecondary),
                ),
              if (!roomy) ...[const SizedBox(height: AppSpace.xs), pill],
            ],
          ),
        ),
        if (roomy) ...[const SizedBox(width: AppSpace.sm), pill],
      ],
    );
  }
}

/// A method that is ready says so on one line; its account and what can be
/// changed open under it. Any other method shows everything at once.
class _MethodCard extends StatefulWidget {
  const _MethodCard({
    required this.header,
    required this.settled,
    required this.startOpen,
    required this.children,
  });

  final Widget header;
  final bool settled;
  final bool startOpen;
  final List<Widget> children;

  @override
  State<_MethodCard> createState() => _MethodCardState();
}

class _MethodCardState extends State<_MethodCard> {
  late bool _open = widget.startOpen;

  @override
  Widget build(BuildContext context) {
    final folds = widget.settled && widget.children.isNotEmpty;
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (!folds)
            widget.header
          else
            Semantics(
              button: true,
              expanded: _open,
              hint: L.of(context).payoutMethodMore,
              child: InkWell(
                onTap: () => setState(() => _open = !_open),
                borderRadius: AppRadius.rMd,
                child: Row(
                  children: [
                    Expanded(child: widget.header),
                    const SizedBox(width: AppSpace.xs),
                    Icon(
                      _open
                          ? Icons.expand_less_rounded
                          : Icons.expand_more_rounded,
                      color: context.colors.textTertiary,
                    ),
                  ],
                ),
              ),
            ),
          if (!folds || _open) ...widget.children,
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// DZD Card (CCP / RIP)
// ---------------------------------------------------------------------------

class _DzdCard extends StatelessWidget {
  const _DzdCard({
    required this.dzd,
    required this.isBusy,
    required this.actionRunning,
    required this.consentLoading,
    required this.setupAvailable,
    required this.keepsEur,
    required this.startOpen,
    required this.inFooter,
    this.onConsent,
  });

  final DzdPayoutMethod dzd;
  final bool isBusy;
  final bool actionRunning;
  final bool consentLoading;
  final bool setupAvailable;
  final bool keepsEur;
  final bool startOpen;

  /// Adding the account is this page's main button.
  final bool inFooter;
  final VoidCallback? onConsent;

  @override
  Widget build(BuildContext context) {
    final l = L.of(context);
    final text = Theme.of(context).textTheme;
    final c = context.colors;
    final locale = Localizations.localeOf(context);
    final stateCopy = dzdMethodStateCopy(context, dzd.state);
    final profile = dzd.profile;
    final unavailable = setupAvailable
        ? payoutSetupReasonLabel(context, dzd.unavailableReason)
        : null;

    final explainer = switch (dzd.state) {
      DzdPayoutState.notConfigured => l.payoutDzdNotConfiguredBody,
      DzdPayoutState.setupRequired => l.payoutDzdSetupRequiredBody,
      DzdPayoutState.pendingReview => l.payoutDzdPendingReviewBody,
      DzdPayoutState.ready => l.payoutDzdReadyBody,
      // J1.2. The server records three different refusals under one state, and
      // "requires verification or an update" told a Traveler nothing about
      // which of them happened. `review_state` is the reviewer's own recorded
      // decision — a machine code, never their notes — so the card can say
      // whether to resubmit or to use a different account.
      DzdPayoutState.needsAttention => switch (profile?.reviewState) {
        'needs_attention' => l.payoutDzdCorrectionBody,
        'rejected' => l.payoutDzdRejectedBody,
        _ => l.payoutDzdNeedsAttentionBody,
      },
      DzdPayoutState.inactive => l.payoutDzdInactiveBody,
      DzdPayoutState.unknown => l.stateUnexpectedTitle,
    };

    return _MethodCard(
      settled:
          dzd.state == DzdPayoutState.ready &&
          unavailable == null &&
          onConsent == null,
      startOpen: startOpen,
      header: _MethodHeader(
        sign: locale.languageCode == 'ar' ? 'دج' : 'DA',
        title: l.payoutCurrencyDzd,
        subtitle: l.payoutDzdVia,
        state: stateCopy,
      ),
      children: [
        if (dzd.state != DzdPayoutState.ready) ...[
          const SizedBox(height: AppSpace.md),
          Text(
            explainer,
            style: text.bodyMedium?.copyWith(color: c.textSecondary),
          ),
        ],
        if (unavailable != null) ...[
          const SizedBox(height: AppSpace.sm),
          Text(unavailable, style: text.bodySmall),
        ],

        if (profile != null) ...[
          if (dzd.state == DzdPayoutState.inactive) ...[
            const SizedBox(height: AppSpace.sm),
            Text(switch (profile.reviewState) {
              'pending_review' => l.dzdSubmitSuccess,
              'approved' => l.payoutDzdReviewApproved,
              'needs_attention' => l.payoutDzdCorrectionBody,
              'rejected' => l.payoutDzdRejectedBody,
              _ => l.payoutDzdNeedsAttentionBody,
            }, style: text.bodyMedium),
          ],
          if (profile.ccpLastFour != null &&
              profile.ccpLastFour!.isNotEmpty) ...[
            const SizedBox(height: AppSpace.md),
            DetailRow(
              label: l.payoutDzdCcpLabel,
              value: Text(
                '•••• ${profile.ccpLastFour}',
                textDirection: TextDirection.ltr,
                style: text.bodyMedium,
              ),
            ),
          ],
          if (profile.ripLastFour != null &&
              profile.ripLastFour!.isNotEmpty) ...[
            const SizedBox(height: AppSpace.xs),
            DetailRow(
              label: l.payoutDzdRipLabel,
              value: Text(
                '•••• ${profile.ripLastFour}',
                textDirection: TextDirection.ltr,
                style: text.bodyMedium,
              ),
            ),
          ],
          if (profile.submittedAt != null) ...[
            const SizedBox(height: AppSpace.xs),
            DetailRow(
              label: l.timelineDone,
              value: Text(
                LocaleFormats.fullDate(locale, profile.submittedAt!),
                style: text.bodySmall?.copyWith(color: c.textTertiary),
              ),
            ),
          ],
        ],

        if (setupAvailable && dzd.canEditProfile && !inFooter) ...[
          const SizedBox(height: AppSpace.lg),
          _buildDzdActionButton(context),
        ],
        if (onConsent != null) ...[
          const SizedBox(height: AppSpace.lg),
          Text(l.payoutDzdConsentBody),
          if (keepsEur) Text(l.payoutDzdConsentKeepEur),
          const SizedBox(height: AppSpace.sm),
          AppButton(
            label: l.payoutDzdConsentAction,
            variant: AppButtonVariant.secondary,
            isLoading: consentLoading,
            onPressed: isBusy ? null : onConsent,
          ),
        ],
      ],
    );
  }

  Widget _buildDzdActionButton(BuildContext context) {
    final l = L.of(context);
    final (label, icon, variant) = dzd.can('configure_dzd')
        ? (
            l.payoutActionSetupDzd,
            Icons.add_card_rounded,
            AppButtonVariant.secondary,
          )
        : (
            l.payoutActionReplaceDzd,
            Icons.edit_note_rounded,
            AppButtonVariant.secondary,
          );

    return AppButton(
      label: label,
      variant: variant,
      icon: icon,
      onPressed: isBusy
          ? null
          : () {
              if (!actionRunning) context.pushNamed(Routes.dzdProfileSetup);
            },
    );
  }
}
