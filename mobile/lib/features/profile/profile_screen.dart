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
import '../../design/identity.dart';
import '../../design/layout/app_scaffold.dart';
import '../../design/tokens.dart';
import '../../domain/account.dart';
import '../../domain/find_travelers.dart';
import '../../l10n/app_localizations.dart';
import '../shell/app_shell.dart';
import 'profile_photo_section.dart';
import '../auth/account_gate.dart';
import '../auth/email_gate.dart';
import '../auth/guest_states.dart';
import '../common/contact_support.dart';
import '../common/legal_links.dart';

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
    final supportEmail = supportEmailOf(ref);

    if (account == null) {
      return const AppScaffold(
        body: Padding(
          padding: EdgeInsets.all(AppSpace.gutter),
          child: SkeletonDetail(),
        ),
      );
    }

    return AppScaffold(
      topBar: AppTopBar(
        title: l.profileTitle,
        showBack: true,
        onBack: () => _closeProfile(context),
        actions: const [NotificationBell()],
      ),
      body: RefreshIndicator(
        onRefresh: () => ref.read(sessionProvider.notifier).refreshAccount(),
        child: ListView(
          padding: AppScrollPadding.page(context),
          children: [
            _OverviewCard(
              account: account,
              completedDeals: completedDeals,
              rating: rating,
            ),
            ProfilePhotoNotices(account: account),
            const SizedBox(height: AppSpace.lg),

            SectionHeader(title: l.profileTrustIdentity),
            _VerificationCard(account: account),
            if (!account.isEmailVerified)
              _Row(
                icon: Icons.mark_email_unread_outlined,
                label: l.profileVerifyEmail,
                value: l.profileEmailUnverified,
                onTap: () async {
                  final confirmed = await openVerifyEmail(context);
                  if (confirmed) {
                    await ref.read(sessionProvider.notifier).refreshAccount();
                  }
                },
              )
            else
              _Row(
                icon: Icons.mark_email_read_outlined,
                label: l.profileEmailVerified,
              ),
            _Row(
              icon: Icons.star_outline_rounded,
              label: l.profileRatingsAndReviews,
              onTap: () => context.pushNamed(Routes.profileRatings),
            ),
            const SizedBox(height: AppSpace.lg),

            SectionHeader(title: l.profileMoney),
            _Row(
              icon: Icons.payments_outlined,
              label: l.profileEarnings,
              onTap: () => context.pushNamed(Routes.profilePayouts),
            ),
            _Row(
              icon: Icons.account_balance_outlined,
              label: l.payoutMethodsTitle,
              onTap: () => context.pushNamed(Routes.profilePayoutMethods),
            ),
            const SizedBox(height: AppSpace.lg),

            SectionHeader(title: l.profilePreferences),
            _Row(
              icon: Icons.public_rounded,
              label: l.profilePublicAndRoutes,
              onTap: () => context.openPublicProfile(),
            ),
            _Row(
              icon: Icons.add_alert_outlined,
              label: l.alertsTitle,
              onTap: () => context.openRouteAlerts(),
            ),
            _Row(
              icon: Icons.notifications_active_outlined,
              label: l.profileNotificationSettings,
              onTap: () => context.pushNamed(Routes.profileNotifications),
            ),
            _Row(
              icon: Icons.translate_rounded,
              label: l.profileLanguage,
              value: _localeLabel(context, ref),
              onTap: () => context.pushNamed(Routes.profileLanguage),
            ),
            _Row(
              icon: Icons.contrast_rounded,
              label: l.profileAppearance,
              value: _themeLabel(context, ref.watch(themeModeProvider)),
              onTap: () => context.pushNamed(Routes.profileAppearance),
            ),
            _Row(
              icon: Icons.block_rounded,
              label: l.blockedPeopleTitle,
              onTap: () => context.pushNamed(Routes.profileBlocked),
            ),
            const SizedBox(height: AppSpace.lg),

            SectionHeader(title: l.profileHelpAccount),
            if (supportEmail != null)
              _Row(
                icon: Icons.mail_outline_rounded,
                label: l.actionContactSupport,
                onTap: () => openSupportEmail(context, supportEmail),
              ),
            _Row(
              icon: Icons.description_outlined,
              label: l.profileTerms,
              onTap: () => openLegalUrl(context, '/terms'),
            ),
            _Row(
              icon: Icons.privacy_tip_outlined,
              label: l.profilePrivacy,
              onTap: () => openLegalUrl(context, '/privacy'),
            ),
            const SizedBox(height: AppSpace.sm),
            const Divider(height: 1),
            _Row(
              icon: Icons.logout_rounded,
              label: l.authSignOut,
              destructive: true,
              onTap: () => _signOut(context, ref),
            ),
            _Row(
              icon: Icons.delete_outline_rounded,
              label: l.profileDeleteAccount,
              destructive: true,
              onTap: () => context.pushNamed(Routes.profileDeleteAccount),
            ),
            const SizedBox(height: AppSpace.lg),
            const _VersionFooter(),
          ],
        ),
      ),
    );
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

          SectionHeader(title: l.guestSettings),
          _Row(
            icon: Icons.notifications_active_outlined,
            label: l.profileNotificationSettings,
            onTap: () => context.pushNamed(Routes.profileNotifications),
          ),
          _Row(
            icon: Icons.translate_rounded,
            label: l.profileLanguage,
            value: ProfileScreen._localeLabel(context, ref),
            onTap: () => context.pushNamed(Routes.profileLanguage),
          ),
          _Row(
            icon: Icons.contrast_rounded,
            label: l.profileAppearance,
            value: ProfileScreen._themeLabel(
              context,
              ref.watch(themeModeProvider),
            ),
            onTap: () => context.pushNamed(Routes.profileAppearance),
          ),
          const SizedBox(height: AppSpace.lg),

          SectionHeader(title: l.profileSupport),
          _Row(
            icon: Icons.auto_stories_outlined,
            label: l.guestHowItWorks,
            onTap: () => context.openHowItWorks(),
          ),
          _Row(
            icon: Icons.description_outlined,
            label: l.profileTerms,
            onTap: () => openLegalUrl(context, '/terms'),
          ),
          _Row(
            icon: Icons.privacy_tip_outlined,
            label: l.profilePrivacy,
            onTap: () => openLegalUrl(context, '/privacy'),
          ),
          if (supportEmail != null)
            _Row(
              icon: Icons.mail_outline_rounded,
              label: l.actionContactSupport,
              onTap: () => openSupportEmail(context, supportEmail),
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

/// The account at a glance: who they are, whether their identity is verified,
/// the server's published rating and completed-delivery count, and the way to
/// the public profile others see.
class _OverviewCard extends StatelessWidget {
  const _OverviewCard({
    required this.account,
    required this.completedDeals,
    required this.rating,
  });

  final Account account;
  final AsyncValue<int> completedDeals;
  final AsyncValue<TravelerRating> rating;

  @override
  Widget build(BuildContext context) {
    final l = L.of(context);
    final c = context.colors;
    final text = Theme.of(context).textTheme;
    final displayName = account.fullName.trim().isEmpty
        ? account.email
        : account.fullName;
    final identity = _kycState(context, account);
    final identityLabel = identity.tone == StatusTone.good
        ? l.findTravelersIdentityVerified
        : identity.label;
    final summary = rating.value;
    final completed = completedDeals.value;

    return Semantics(
      container: true,
      label: '${l.profileAccount}, $displayName',
      child: AppCard(
        padding: const EdgeInsets.all(AppSpace.lg),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            StampChip(
              label: l.profilePassportStamp,
              color: c.brandStrong,
              angle: -0.025,
            ),
            const SizedBox(height: AppSpace.md),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                ProfilePhotoAvatar(account: account),
                const SizedBox(width: AppSpace.lg),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        displayName,
                        style: text.titleLarge?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                      const SizedBox(height: AppSpace.sm),
                      StatusPill(
                        label: identityLabel,
                        tone: identity.tone,
                        icon: identity.icon,
                        compact: true,
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: AppSpace.lg),
            LayoutBuilder(
              builder: (context, constraints) {
                final twoColumns = constraints.maxWidth >= 240;
                final width = twoColumns
                    ? (constraints.maxWidth - AppSpace.lg) / 2
                    : constraints.maxWidth;
                final ratingValue = summary == null
                    ? '—'
                    : summary.hasScore
                    ? summary.average!.toStringAsFixed(1)
                    : l.profileNoReviewsYet;
                final ratingCaption = summary != null && summary.hasScore
                    ? l.reviewsCount(summary.count)
                    : null;
                return Wrap(
                  spacing: AppSpace.lg,
                  runSpacing: AppSpace.md,
                  children: [
                    _OverviewStat(
                      width: width,
                      label: l.profileRating,
                      value: ratingValue,
                      showStar: summary?.hasScore ?? false,
                      caption: ratingCaption,
                    ),
                    _OverviewStat(
                      width: width,
                      label: l.profileCompletedDeliveries,
                      value: completed?.toString() ?? '—',
                    ),
                  ],
                );
              },
            ),
            const SizedBox(height: AppSpace.md),
            Divider(height: 1, color: c.hairline),
            const SizedBox(height: AppSpace.sm),
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: AppButton(
                label: l.profileViewPublicProfile,
                variant: AppButtonVariant.tertiary,
                icon: Icons.public_rounded,
                expand: false,
                onPressed: () => context.openPublicProfile(),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _OverviewStat extends StatelessWidget {
  const _OverviewStat({
    required this.width,
    required this.label,
    required this.value,
    this.caption,
    this.showStar = false,
  });

  final double width;
  final String label;
  final String value;
  final String? caption;
  final bool showStar;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final text = Theme.of(context).textTheme;
    final figure = Text(value, style: text.titleMedium);
    return SizedBox(
      width: width,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label.toUpperCase(),
            style: text.labelSmall?.copyWith(
              color: c.textTertiary,
              letterSpacing: 0.7,
            ),
          ),
          const SizedBox(height: AppSpace.xs),
          if (showStar)
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  Icons.star_rounded,
                  size: AppIconSize.medium,
                  color: c.attention,
                ),
                const SizedBox(width: AppSpace.xs),
                Flexible(child: figure),
              ],
            )
          else
            figure,
          if (caption != null) ...[
            const SizedBox(height: AppSpace.xs),
            Text(
              caption!,
              style: text.bodySmall?.copyWith(color: c.textSecondary),
            ),
          ],
        ],
      ),
    );
  }
}

/// Identity verification keeps its own card in Trust and identity: the status
/// and, when the member must act, the action that resolves it.
class _VerificationCard extends StatelessWidget {
  const _VerificationCard({required this.account});

  final Account account;

  @override
  Widget build(BuildContext context) {
    final l = L.of(context);
    final state = _kycState(context, account);

    return AppCard(
      accent: state.tone,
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

/// One settings row for the whole profile: icon, label, optional value and
/// chevron. A row with no action is a status, and carries no chevron.
class _Row extends StatelessWidget {
  const _Row({
    required this.icon,
    required this.label,
    this.value,
    this.onTap,
    this.destructive = false,
  });

  final IconData icon;
  final String label;
  final String? value;
  final VoidCallback? onTap;
  final bool destructive;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final text = Theme.of(context).textTheme;
    final enabled = onTap != null;
    final color = destructive ? c.danger : c.textPrimary;

    return Semantics(
      button: enabled,
      enabled: enabled,
      label: value == null ? label : '$label, $value',
      onTap: onTap,
      child: ExcludeSemantics(
        child: InkWell(
          onTap: onTap,
          borderRadius: AppRadius.rSm,
          child: Container(
            constraints: const BoxConstraints(minHeight: AppSpace.minTapTarget),
            padding: const EdgeInsets.symmetric(vertical: AppSpace.sm),
            child: LayoutBuilder(
              builder: (context, box) => Row(
                children: [
                  Icon(
                    icon,
                    size: AppIconSize.medium,
                    color: destructive ? c.danger : c.textTertiary,
                  ),
                  const SizedBox(width: AppSpace.lg),
                  Expanded(
                    child: Text(
                      label,
                      style: text.bodyLarge?.copyWith(color: color),
                    ),
                  ),
                  if (value != null) ...[
                    const SizedBox(width: AppSpace.sm),
                    // Its own width, but never more than 40% of the row: a
                    // long translated value or a large text size wraps here
                    // instead of squeezing the label to nothing or overflowing.
                    ConstrainedBox(
                      constraints: BoxConstraints(maxWidth: box.maxWidth * 0.4),
                      child: Text(
                        value!,
                        textAlign: TextAlign.end,
                        style: text.bodyMedium?.copyWith(
                          color: c.textSecondary,
                        ),
                      ),
                    ),
                  ],
                  if (enabled) ...[
                    const SizedBox(width: AppSpace.sm),
                    Icon(
                      Icons.chevron_right_rounded,
                      size: AppIconSize.medium,
                      color: c.textTertiary,
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
