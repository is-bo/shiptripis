/// Profile.
///
/// The account hub: who I am, how trustworthy I am, my money, my preferences
/// and the way out. It is a pushed screen opened from the avatar in every tab
/// header, so the back arrow always returns to where the person was.
///
/// Everything here is the server's own answer: the account's KYC state, the
/// published rating summary and the completed-delivery count. Nothing is
/// averaged or guessed on the phone; an unrated member reads "No reviews yet",
/// never a zero-star score.
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/app_settings.dart';
import '../../app/local_currency.dart';
import '../../app/app_state.dart';
import '../../app/router.dart';
import '../../core/env/app_version.dart';
import '../../core/session/session.dart';
import '../../core/session/session_core.dart';
import '../../design/components/feedback.dart';
import '../../design/components/navigation.dart';
import '../../design/components/primitives.dart';
import '../../design/components/sheets.dart';
import '../../design/components/status.dart';
import '../../design/layout/app_scaffold.dart';
import '../../design/tokens.dart';
import '../../domain/account.dart';
import '../../l10n/app_localizations.dart';
import 'profile_photo_section.dart';
import '../auth/account_gate.dart';
import '../auth/email_gate.dart';
import '../auth/guest_states.dart';
import '../common/contact_support.dart';
import '../common/legal_links.dart';
import '../common/person_face.dart';

class ProfileScreen extends ConsumerWidget {
  const ProfileScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = L.of(context);
    final account = ref.watch(accountProvider);
    if (account == null && ref.watch(isGuestProvider)) {
      return const _GuestProfile();
    }
    final completedDeals = ref.watch(completedDealsCountProvider);
    final rating = ref.watch(ownRatingSummaryProvider);

    if (account == null) {
      return const AppScaffold(
        body: Padding(
          padding: EdgeInsets.all(AppSpace.gutter),
          child: SkeletonDetail(),
        ),
      );
    }

    final verified =
        account.isKycVerified || account.kycStatus == KycStatus.verified;
    return AppScaffold(
      topBar: AppTopBar(
        title: l.profileTitle,
        showBack: true,
        showTitle: false,
        onBack: () => _closeProfile(context),
      ),
      body: RefreshIndicator(
        onRefresh: () => ref.read(sessionProvider.notifier).refreshAccount(),
        child: ListView(
          padding: AppScrollPadding.page(context),
          children: [
            PersonFace(
              avatar: ProfilePhotoAvatar(account: account),
              name: account.fullName.trim().isEmpty
                  ? account.email
                  : account.fullName,
              rating: rating.value,
              unrated: l.profileNoReviewsYet,
              deliveries: completedDeals.value,
              notes: [if (verified) l.findTravelersIdentityVerified],
            ),
            ProfilePhotoNotices(account: account),
            const SizedBox(height: AppSpace.lg),
            if (!verified) ...[
              _VerificationCard(account: account),
              const SizedBox(height: AppSpace.lg),
            ],
            if (!account.isEmailVerified) ...[
              AppRowCard(
                children: [
                  AppRow(
                    icon: Icons.mark_email_unread_outlined,
                    title: l.profileVerifyEmail,
                    subtitle: l.profileEmailUnverified,
                    subtitleColor: context.colors.attention,
                    onTap: () async {
                      final confirmed = await openVerifyEmail(context);
                      if (confirmed) {
                        await ref
                            .read(sessionProvider.notifier)
                            .refreshAccount();
                      }
                    },
                  ),
                ],
              ),
              const SizedBox(height: AppSpace.lg),
            ],
            AppRowCard(
              children: [
                AppRow(
                  icon: Icons.payments_outlined,
                  title: l.profileEarnings,
                  onTap: () => context.pushNamed(Routes.profilePayouts),
                ),
                AppRow(
                  icon: Icons.visibility_outlined,
                  title: l.profilePublicAndRoutes,
                  onTap: () => context.openPublicProfile(),
                ),
                _ValueRow(
                  icon: Icons.star_outline_rounded,
                  title: l.profileRatingsAndReviews,
                  value: rating.value?.count.toString(),
                  onTap: () => context.pushNamed(Routes.profileRatings),
                ),
              ],
            ),
            const SizedBox(height: AppSpace.lg),
            AppRowCard(
              children: [
                AppRow(
                  icon: Icons.notifications_none_rounded,
                  title: l.alertsTitle,
                  onTap: () => context.openRouteAlerts(),
                ),
                ..._deviceRows(context, ref),
              ],
            ),
            const SizedBox(height: AppSpace.lg),
            AppRowCard(
              children: [
                AppRow(
                  icon: Icons.account_balance_outlined,
                  title: l.payoutMethodsTitle,
                  onTap: () => context.pushNamed(Routes.profilePayoutMethods),
                ),
                AppRow(
                  icon: Icons.notifications_active_outlined,
                  title: l.profileNotificationSettings,
                  onTap: () => context.pushNamed(Routes.profileNotifications),
                ),
                AppRow(
                  icon: Icons.block_rounded,
                  title: l.blockedPeopleTitle,
                  onTap: () => context.pushNamed(Routes.profileBlocked),
                ),
                if (account.isEmailVerified)
                  AppRow(
                    icon: Icons.mark_email_read_outlined,
                    title: l.profileEmailVerified,
                  ),
              ],
            ),
            const SizedBox(height: AppSpace.lg),
            AppRowCard(children: _helpRows(context, signedIn: true)),
            const SizedBox(height: AppSpace.lg),
            AppRowCard(
              children: [
                AppRow(
                  leading: Icon(
                    Icons.logout_rounded,
                    size: AppIconSize.large,
                    color: context.colors.danger,
                  ),
                  title: l.authSignOut,
                  onTap: () => _signOut(context, ref),
                ),
                AppRow(
                  leading: Icon(
                    account.deletionConfirmedAt != null
                        ? Icons.pending_actions_rounded
                        : Icons.delete_outline_rounded,
                    size: AppIconSize.large,
                    color: account.deletionConfirmedAt != null
                        ? context.colors.attention
                        : context.colors.danger,
                  ),
                  title: account.deletionConfirmedAt != null
                      ? l.deleteAccountBeingDeletedTitle
                      : l.profileDeleteAccount,
                  onTap: () => context.pushNamed(Routes.profileDeleteAccount),
                ),
              ],
            ),
            const SizedBox(height: AppSpace.lg),
            const _VersionFooter(),
          ],
        ),
      ),
    );
  }

  /// What belongs to this phone: its language, its currency and its light. The
  /// same three rows
  /// with an account and without one.
  static List<Widget> _deviceRows(BuildContext context, WidgetRef ref) {
    final l = L.of(context);
    return [
      _ValueRow(
        icon: Icons.translate_rounded,
        title: l.profileLanguage,
        value: _localeLabel(context, ref),
        onTap: () => context.pushNamed(Routes.profileLanguage),
      ),
      _ValueRow(
        icon: Icons.currency_exchange_rounded,
        title: l.profileCurrency,
        value: ref.watch(currencyProvider),
        onTap: () => context.pushNamed(Routes.profileCurrency),
      ),
      _ValueRow(
        icon: Icons.dark_mode_outlined,
        title: l.profileAppearance,
        value: _themeLabel(context, ref.watch(themeModeProvider)),
        onTap: () => context.pushNamed(Routes.profileAppearance),
      ),
    ];
  }

  static List<Widget> _helpRows(
    BuildContext context, {
    required bool signedIn,
    String? supportEmail,
  }) {
    final l = L.of(context);
    return [
      if (signedIn)
        AppRow(
          icon: Icons.support_agent_rounded,
          title: l.actionContactSupport,
          onTap: () => context.openSupport(),
        )
      else if (supportEmail != null)
        AppRow(
          icon: Icons.mail_outline_rounded,
          title: l.actionContactSupport,
          onTap: () => openSupportEmail(context, supportEmail),
        ),
      AppRow(
        icon: Icons.description_outlined,
        title: l.profileTerms,
        onTap: () => openLegalUrl(context, '/terms'),
      ),
      AppRow(
        icon: Icons.privacy_tip_outlined,
        title: l.profilePrivacy,
        onTap: () => openLegalUrl(context, '/privacy'),
      ),
    ];
  }

  static String _localeLabel(BuildContext context, WidgetRef ref) {
    final l = L.of(context);
    final chosen = ref.watch(localeProvider);
    if (chosen == null) return l.profileLanguageSystem;
    return switch (chosen.languageCode) {
      'fr' => 'Français',
      'ar' => 'العربية',
      _ => 'English',
    };
  }

  static String _themeLabel(BuildContext context, ThemeMode mode) {
    final l = L.of(context);
    return switch (mode) {
      ThemeMode.light => l.profileAppearanceLight,
      ThemeMode.dark => l.profileAppearanceDark,
      ThemeMode.system => l.profileAppearanceSystem,
    };
  }

  Future<void> _signOut(BuildContext context, WidgetRef ref) async {
    final l = L.of(context);
    final confirmed = await confirmAction(
      context,
      title: l.authSignOutConfirmTitle,
      body: l.authSignOutConfirmBody,
      confirmLabel: l.authSignOut,
      isDestructive: true,
    );
    if (!confirmed || !context.mounted) return;
    try {
      await ref.read(sessionProvider.notifier).signOut();
    } on SessionNotSaved catch (error) {
      if (context.mounted) AppSnack.failure(context, error);
    }
  }
}

/// Leaves Profile: back to the tab it was opened from, or Home when a link
/// opened it on its own.
void _closeProfile(BuildContext context) {
  if (context.canPop()) {
    context.pop();
  } else {
    context.goHome();
  }
}

/// The identity state the account already carries, in one place so the
/// overview and the verification card can never disagree.
({String label, StatusTone tone, IconData icon, String? action, String? body})
_kycState(BuildContext context, Account account) {
  final l = L.of(context);
  final status = account.isKycVerified ? KycStatus.verified : account.kycStatus;
  return switch (status) {
    KycStatus.verified => (
      label: l.kycStatusApproved,
      tone: StatusTone.good,
      icon: Icons.verified_rounded,
      action: null,
      body: null,
    ),
    KycStatus.pending => (
      label: l.kycStatusPending,
      tone: StatusTone.waiting,
      icon: Icons.hourglass_top_rounded,
      action: null,
      body: l.kycPendingBody,
    ),
    KycStatus.rejected => (
      label: l.kycStatusRejected,
      tone: StatusTone.bad,
      icon: Icons.error_outline_rounded,
      action: l.kycRetryAction,
      body:
          account.kycRejectionReason != null &&
              account.kycRejectionReason!.trim().isNotEmpty
          ? l.proofRejectedReason(account.kycRejectionReason!.trim())
          : l.kycRejectedBody,
    ),
    KycStatus.unverified || KycStatus.unknown => (
      label: l.kycStatusNotStarted,
      tone: StatusTone.action,
      icon: Icons.badge_outlined,
      action: l.kycStartAction,
      body: null,
    ),
  };
}

/// Profile for someone without an account: the way in, and the settings
/// that do not need one.
class _GuestProfile extends ConsumerWidget {
  const _GuestProfile();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = L.of(context);
    final c = context.colors;
    final text = Theme.of(context).textTheme;
    final supportEmail = supportEmailOf(ref);

    return AppScaffold(
      topBar: AppTopBar(
        title: l.profileTitle,
        showBack: true,
        onBack: () => _closeProfile(context),
      ),
      body: ListView(
        padding: AppScrollPadding.page(context),
        children: [
          const SignedOutNotice(),
          AppCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(
                  Icons.person_outline_rounded,
                  size: AppIconSize.large,
                  color: c.brandInk,
                ),
                const SizedBox(height: AppSpace.md),
                Text(l.guestProfileTitle, style: text.titleMedium),
                const SizedBox(height: AppSpace.sm),
                Text(
                  l.guestProfileBody,
                  style: text.bodyMedium?.copyWith(color: c.textSecondary),
                ),
                const SizedBox(height: AppSpace.lg),
                AppButton(
                  label: l.authSignUp,
                  onPressed: () =>
                      ensureAccount(context, AccountReason.generic),
                ),
                const SizedBox(height: AppSpace.sm),
                AppButton(
                  label: l.authSignIn,
                  variant: AppButtonVariant.secondary,
                  onPressed: () => openSignIn(context),
                ),
              ],
            ),
          ),
          const SizedBox(height: AppSpace.lg),

          AppRowCard(
            children: [
              AppRow(
                icon: Icons.notifications_active_outlined,
                title: l.profileNotificationSettings,
                onTap: () => context.pushNamed(Routes.profileNotifications),
              ),
              ...ProfileScreen._deviceRows(context, ref),
            ],
          ),
          const SizedBox(height: AppSpace.lg),
          AppRowCard(
            children: [
              AppRow(
                icon: Icons.auto_stories_outlined,
                title: l.guestHowItWorks,
                onTap: () => context.openHowItWorks(),
              ),
              ...ProfileScreen._helpRows(
                context,
                signedIn: false,
                supportEmail: supportEmail,
              ),
            ],
          ),
          const SizedBox(height: AppSpace.lg),
          const _VersionFooter(),
        ],
      ),
    );
  }
}

/// The installed version and build, as the platform reports them. Only this
/// line waits on the platform; until it answers, or if it cannot, the footer
/// is simply absent.
class _VersionFooter extends ConsumerWidget {
  const _VersionFooter();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final version = ref.watch(appVersionProvider).value;
    if (version == null) return const SizedBox.shrink();
    return Center(
      child: Text(
        L.of(context).profileVersion(version),
        style: Theme.of(
          context,
        ).textTheme.bodySmall?.copyWith(color: context.colors.textTertiary),
      ),
    );
  }
}

/// Where the identity check stands and, when the member must act, the action
/// that resolves it. A verified member has the tick on their picture instead.
class _VerificationCard extends StatelessWidget {
  const _VerificationCard({required this.account});

  final Account account;

  @override
  Widget build(BuildContext context) {
    final l = L.of(context);
    final state = _kycState(context, account);

    return AppCard(
      onTap: state.action == null ? null : () => context.openKyc(),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  l.profileVerification,
                  style: Theme.of(context).textTheme.titleSmall,
                ),
              ),
              StatusPill(
                label: state.label,
                tone: state.tone,
                icon: state.icon,
                compact: true,
              ),
            ],
          ),
          if (state.body != null) ...[
            const SizedBox(height: AppSpace.md),
            Text(
              state.body!,
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                color: context.colors.textSecondary,
              ),
            ),
          ],
          if (state.action != null) ...[
            const SizedBox(height: AppSpace.md),
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: AppButton(
                label: state.action!,
                variant: AppButtonVariant.secondary,
                expand: false,
                onPressed: () => context.openKyc(),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// A row with what is chosen now at its end.
class _ValueRow extends StatelessWidget {
  const _ValueRow({
    required this.icon,
    required this.title,
    required this.onTap,
    this.value,
  });

  final IconData icon;
  final String title;
  final String? value;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return LayoutBuilder(
      builder: (context, box) => AppRow(
        icon: icon,
        title: title,
        onTap: onTap,
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (value case final value?)
              // Never more than a third of the row: a long translated value or
              // a large text size wraps here instead of squeezing the label.
              ConstrainedBox(
                constraints: BoxConstraints(maxWidth: box.maxWidth / 3),
                child: Text(
                  value,
                  textAlign: TextAlign.end,
                  style: Theme.of(
                    context,
                  ).textTheme.bodyLarge?.copyWith(color: c.textSecondary),
                ),
              ),
            const SizedBox(width: AppSpace.xs),
            Icon(
              Icons.chevron_right_rounded,
              size: AppIconSize.large,
              color: c.textTertiary,
            ),
          ],
        ),
      ),
    );
  }
}
