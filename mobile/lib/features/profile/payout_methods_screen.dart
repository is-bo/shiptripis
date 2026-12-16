/// Payout methods management screen.
///
/// Gives travelers full visibility and control over their payout rails
/// (Stripe Connect for EUR, CCP/RIP for DZD) and their payout preference.
///
/// Adheres strictly to the H6A contract:
/// - Never calculates readiness or eligibility client-side.
/// - Dynamic actions driven entirely by server `available_actions`.
/// - Re-checks Stripe readiness on return from browser onboarding/dashboard.
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../app/app_state.dart';
import '../../app/router.dart';
import '../../core/api/api_exception.dart';
import '../../core/api/error_codes.dart';
import '../../core/session/session.dart';
import '../../core/format/locale_formats.dart';
import '../../data/repositories.dart';
import '../../design/components/feedback.dart';
import '../../design/components/navigation.dart';
import '../../design/components/primitives.dart';
import '../../design/components/status.dart';
import '../../design/layout/app_scaffold.dart';
import '../../design/tokens.dart';
import '../../domain/payout.dart';
import '../../l10n/app_localizations.dart';
import '../common/status_copy.dart';
import '../auth/email_gate.dart';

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

  Future<String?> _legalCountry(EurPayoutMethod? eur) async {
    final countries = _eurCountries(eur);
    if (eur == null || countries.isEmpty) return null;
    final existing = eur.country;
    if (existing != null &&
        eur.countrySupported == true &&
        countries.contains(existing)) {
      return existing;
    }
    final l = L.of(context);
    return showDialog<String>(
      context: context,
      builder: (ctx) => SimpleDialog(
        title: Text(l.payoutLegalCountryTitle),
        children: [
          Padding(
            padding: const EdgeInsets.all(AppSpace.md),
            child: Text(
              eur.manualCountries.isEmpty
                  ? l.payoutLegalCountryBody
                  : '${l.payoutLegalCountryBody}\n\n'
                        '${l.payoutLegalCountryManualHint}',
            ),
          ),
          for (final country in countries)
            SimpleDialogOption(
              padding: const EdgeInsets.symmetric(
                horizontal: AppSpace.lg,
                vertical: AppSpace.lg,
              ),
              onPressed: () => Navigator.of(ctx).pop(country),
              child: Text(_countryName(l, country)),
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

  Future<void> _handleEurAction(PayoutMethodsSummary shown, String action) =>
      _run(action, (repo, session) async {
        final eur = shown.eur;
        if (!shown.setupAvailable || eur == null || !eur.can(action)) return;
        switch (action) {
          case 'configure_eur':
            final choice = _eurChoice(shown);
            final needsPreference =
                shown.preference != choice || eur.countrySupported != true;
            if (needsPreference && !shown.canChoose(choice)) return;
            final country = await _legalCountry(eur);
            if (!mounted || !_ownsSession(session) || country == null) return;
            if (needsPreference) {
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
          case 'configure_eur_manual':
          case 'replace_eur_manual_profile':
            await context.pushNamed(Routes.eurManualProfileSetup);
          case 'resume_eur_setup':
            final result = await repo.startStripeOnboarding();
            if (mounted && _ownsSession(session)) {
              await _openStripe(result.onboardingUrl, session);
            }
          case 'manage_eur':
            final url = await repo.openStripeDashboard();
            if (mounted && _ownsSession(session)) {
              await _openStripe(url, session);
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
    final opened = await launchUrl(uri, mode: LaunchMode.externalApplication);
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

  @override
  Widget build(BuildContext context) {
    final l = L.of(context);
    final summaryAsync = ref.watch(payoutMethodsProvider);
    final busy = summaryAsync.hasError;

    return AppScaffold(
      topBar: AppTopBar(title: l.payoutMethodsTitle, showBack: true),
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
            final wantsDzd =
                summary.preference == PayoutPreference.dzdOnly ||
                summary.preference == PayoutPreference.both;
            final keepsEur = summary.preference == PayoutPreference.eurOnly;
            final dzdChoice = keepsEur
                ? PayoutPreference.both
                : PayoutPreference.dzdOnly;
            final eurChoice = _eurChoice(summary);
            final canConfigureEur =
                (summary.preference == eurChoice &&
                    eur?.countrySupported == true) ||
                summary.canChoose(eurChoice);
            final eurCard = eur == null
                ? null
                : _EurCard(
                    eur: eur,
                    isBusy: busy || !summary.setupAvailable,
                    busyAction: _busyAction,
                    setupAvailable: summary.setupAvailable,
                    canConfigure: canConfigureEur,
                    onAction: (action) => _handleEurAction(summary, action),
                  );
            final dzd = summary.dzd;
            final dzdCard =
                dzd == null ||
                    (!dzd.supported &&
                        !wantsDzd &&
                        dzd.profile == null &&
                        !dzd.canEditProfile)
                ? null
                : _DzdCard(
                    dzd: dzd,
                    setupAvailable: summary.setupAvailable,
                    isBusy: busy || !summary.setupAvailable,
                    actionRunning: _busyAction != null,
                    consentLoading: _busyAction == dzdChoice,
                    keepsEur: keepsEur,
                    onConsent:
                        !wantsDzd &&
                            dzd.profile != null &&
                            summary.canChoose(dzdChoice)
                        ? () => _choose(summary, dzdChoice)
                        : null,
                  );
            final preference = _PreferenceCard(
              summary: summary,
              isBusy: busy,
              onSelect: (choice) => _choose(summary, choice),
            );
            return ListView(
              padding: AppScrollPadding.page(context),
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
                if ((widget.focus == PayoutRail.stripeEur ||
                        widget.focus == PayoutRail.manualEur) &&
                    eurCard != null) ...[
                  eurCard,
                  const SizedBox(height: AppSpace.lg),
                ],
                if (widget.focus == PayoutRail.manualDzd &&
                    dzdCard != null) ...[
                  dzdCard,
                  const SizedBox(height: AppSpace.lg),
                ],
                preference,
                const SizedBox(height: AppSpace.lg),
                if (widget.focus != PayoutRail.stripeEur &&
                    widget.focus != PayoutRail.manualEur &&
                    eurCard != null) ...[
                  eurCard,
                  const SizedBox(height: AppSpace.lg),
                ],
                if (widget.focus != PayoutRail.manualDzd &&
                    dzdCard != null) ...[
                  dzdCard,
                  const SizedBox(height: AppSpace.lg),
                ],
                AppButton(
                  label: l.payoutViewHistoryAction,
                  variant: AppButtonVariant.secondary,
                  icon: Icons.history_rounded,
                  onPressed: () => context.pushNamed(Routes.profilePayouts),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

PayoutPreference _eurChoice(PayoutMethodsSummary summary) =>
    summary.preference == PayoutPreference.dzdOnly ||
        summary.preference == PayoutPreference.both
    ? PayoutPreference.both
    : PayoutPreference.eurOnly;

String _countryName(L l, String country) => switch (country) {
  'FR' => l.countryNameFrance,
  'DE' => l.countryNameGermany,
  'ES' => l.countryNameSpain,
  'DZ' => l.countryNameAlgeria,
  'AE' => l.countryNameUnitedArabEmirates,
  'TR' => l.countryNameTurkiye,
  'CN' => l.countryNameChina,
  'QA' => l.countryNameQatar,
  'SA' => l.countryNameSaudiArabia,
  'MA' => l.countryNameMorocco,
  'TN' => l.countryNameTunisia,
  'GB' => l.countryNameUnitedKingdom,
  'US' => l.countryNameUnitedStates,
  'CA' => l.countryNameCanada,
  _ => country,
};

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
    required this.onAction,
  });

  final EurPayoutMethod eur;
  final bool isBusy;
  final Object? busyAction;
  final bool setupAvailable;
  final bool canConfigure;
  final ValueChanged<String> onAction;

  @override
  Widget build(BuildContext context) {
    final l = L.of(context);
    final text = Theme.of(context).textTheme;
    final c = context.colors;
    final stateCopy = eurMethodStateCopy(context, eur.state);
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

    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                eur.isManual
                    ? Icons.account_balance_rounded
                    : Icons.euro_rounded,
                size: AppIconSize.large,
                color: c.brandInk,
              ),
              const SizedBox(width: AppSpace.sm),
              Expanded(
                child: Text(
                  eur.isManual ? l.payoutEurManualTitle : l.payoutEurTitle,
                  style: text.titleSmall?.copyWith(fontWeight: FontWeight.w600),
                ),
              ),
            ],
          ),
          const SizedBox(height: AppSpace.sm),
          StatusPill(
            label: stateCopy.label,
            tone: stateCopy.tone,
            icon: stateCopy.icon,
            compact: true,
          ),
          const SizedBox(height: AppSpace.xs),
          Text(
            unavailable ?? explainer,
            style: text.bodySmall?.copyWith(color: c.textSecondary),
          ),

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

          if ((eur.accountCountry ?? eur.country) case final country?) ...[
            const SizedBox(height: AppSpace.md),
            DetailRow(
              // This row names the account's legal country, not a role. It was
              // labelled "Switch role" on the live page.
              label: eur.isManual
                  ? l.payoutEurBankCountryLabel
                  : l.payoutLegalCountryLabel,
              value: Text(
                _countryName(l, country),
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
                  !canConfigure)
                Text(l.payoutEurChooseBeforeSetup)
              else
                _buildEurActionButton(context, action),
              const SizedBox(height: AppSpace.sm),
            ],
          ],
        ],
      ),
    );
  }

  Widget _buildEurActionButton(BuildContext context, String action) {
    final l = L.of(context);
    final (label, icon, variant) = switch (action) {
      'configure_eur' => (
        l.payoutActionSetupEur,
        Icons.add_link_rounded,
        AppButtonVariant.primary,
      ),
      'configure_eur_manual' => (
        l.payoutActionSetupEurManual,
        Icons.account_balance_rounded,
        AppButtonVariant.primary,
      ),
      'replace_eur_manual_profile' => (
        l.payoutActionReplaceEurManual,
        Icons.edit_note_rounded,
        AppButtonVariant.secondary,
      ),
      'resume_eur_setup' => (
        l.payoutActionResumeEur,
        Icons.play_arrow_rounded,
        AppButtonVariant.primary,
      ),
      'manage_eur' => (
        l.payoutActionManageEur,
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
    this.onConsent,
  });

  final DzdPayoutMethod dzd;
  final bool isBusy;
  final bool actionRunning;
  final bool consentLoading;
  final bool setupAvailable;
  final bool keepsEur;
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

    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                Icons.account_balance_rounded,
                size: AppIconSize.large,
                color: c.brandInk,
              ),
              const SizedBox(width: AppSpace.sm),
              Expanded(
                child: Text(
                  l.payoutDzdTitle,
                  style: text.titleSmall?.copyWith(fontWeight: FontWeight.w600),
                ),
              ),
            ],
          ),
          const SizedBox(height: AppSpace.sm),
          StatusPill(
            label: stateCopy.label,
            tone: stateCopy.tone,
            icon: stateCopy.icon,
            compact: true,
          ),
          const SizedBox(height: AppSpace.xs),
          Text(
            explainer,
            style: text.bodySmall?.copyWith(color: c.textSecondary),
          ),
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

          if (setupAvailable && dzd.canEditProfile) ...[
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
      ),
    );
  }

  Widget _buildDzdActionButton(BuildContext context) {
    final l = L.of(context);
    final (label, icon, variant) = dzd.can('configure_dzd')
        ? (
            l.payoutActionSetupDzd,
            Icons.add_card_rounded,
            AppButtonVariant.primary,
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
