/// Deleting the account from inside the app (App Store 5.1.1(v), Google Play
/// User Data).
///
/// The server decides everything (`/api/me/deletion`): what still has to be
/// finished, whether the password is asked, and whether Apple has to confirm.
/// This screen shows that answer, collects the confirmation and, once the
/// server has deleted the account, clears the phone and lands on Profile as a
/// guest with a notice that says it is done.
library;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/router.dart';
import '../../core/api/api_exception.dart';
import '../../core/api/error_codes.dart';
import '../../core/auth/social_sign_in.dart';
import '../../core/format/locale_formats.dart';
import '../../core/session/session.dart';
import '../../design/components/feedback.dart';
import '../../design/components/forms.dart';
import '../../design/components/navigation.dart';
import '../../design/components/primitives.dart';
import '../../design/components/sheets.dart';
import '../../design/components/status.dart';
import '../../design/layout/app_scaffold.dart';
import '../../design/tokens.dart';
import '../../domain/account.dart';
import '../../l10n/app_localizations.dart';
import '../common/contact_support.dart';

final accountDeletionCheckProvider =
    FutureProvider.autoDispose<AccountDeletionCheck>(
      (ref) => ref.watch(authRepositoryProvider).deletionCheck(),
    );

class DeleteAccountScreen extends ConsumerStatefulWidget {
  const DeleteAccountScreen({super.key});

  @override
  ConsumerState<DeleteAccountScreen> createState() =>
      _DeleteAccountScreenState();
}

class _DeleteAccountScreenState extends ConsumerState<DeleteAccountScreen> {
  final _password = TextEditingController();
  bool _obscure = true;
  bool _busy = false;
  String? _passwordError;

  /// The request a 409 reported, until the refreshed check carries it.
  AccountDeletionRequest? _savedRequest;

  @override
  void dispose() {
    _password.dispose();
    super.dispose();
  }

  /// Apple can only be asked on an iPhone build that offers Sign in with
  /// Apple; anywhere else an Apple account is deleted from such a phone or
  /// by support.
  bool get _canAskApple => ref.read(socialSignInProvider).offersApple;

  Future<void> _delete(AccountDeletionCheck check) async {
    final l = L.of(context);
    if (check.passwordRequired && _password.text.isEmpty) {
      setState(() => _passwordError = l.deleteAccountPasswordMissing);
      return;
    }
    setState(() => _passwordError = null);
    final confirmed = await confirmAction(
      context,
      title: l.deleteAccountConfirmTitle,
      body: l.deleteAccountConfirmBody,
      confirmLabel: l.deleteAccountConfirm,
      isDestructive: true,
    );
    if (!mounted || !confirmed) return;

    setState(() => _busy = true);
    try {
      String? googleToken;
      if (check.googleAuthorizationRequired) {
        final social = ref.read(socialSignInProvider);
        await social.signOut();
        if (!mounted) return;
        final credential = await social.google();
        if (!mounted || credential == null) return;
        googleToken = credential.idToken;
      }
      String? appleCode;
      if (check.appleAuthorizationRequired) {
        appleCode = await ref
            .read(socialSignInProvider)
            .appleAuthorizationCode();
        // The person closed Apple's sheet: nothing happens.
        if (!mounted || appleCode == null) return;
      }
      await ref
          .read(authRepositoryProvider)
          .deleteAccount(
            password: check.passwordRequired ? _password.text : null,
            appleAuthorizationCode: appleCode,
            googleIdToken: googleToken,
          );
      if (!mounted) return;
      // The member's screens end with the account: the next ones open on
      // Home, which says the account was deleted.
      await ref.read(sessionProvider.notifier).accountDeleted();
    } on SocialSignInFailure catch (error) {
      if (mounted) {
        AppSnack.info(
          context,
          error.provider == SocialProvider.google
              ? l.socialGoogleFailed
              : l.socialAppleFailed,
        );
      }
    } on ApiException catch (error) {
      if (mounted) _explain(error);
    } on Object catch (error) {
      if (mounted) AppSnack.failure(context, error);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _explain(ApiException error) {
    final l = L.of(context);
    final code = error.code;
    if (code == ApiErrorCode.passwordIncorrect) {
      setState(() => _passwordError = l.deleteAccountPasswordIncorrect);
    } else if (code == ApiErrorCode.accountDeletionBlocked) {
      // The server kept the attempt: say so, and read the list again.
      setState(
        () => _savedRequest = AccountDeletionRequest.tryParse(
          error.extras['request_reference'],
          error.extras['requested_at'],
        ),
      );
      ref.invalidate(accountDeletionCheckProvider);
    } else if (code == ApiErrorCode.googleAuthorizationRefused) {
      AppSnack.info(context, l.deleteAccountGoogleNote);
    } else if (code == ApiErrorCode.googleAuthorizationUnavailable) {
      AppSnack.info(context, l.socialGoogleUnavailable);
    } else if (code == ApiErrorCode.appleAuthorizationRequired ||
        code == ApiErrorCode.googleAuthorizationRequired) {
      // Something changed since the screen read it: read it again.
      ref.invalidate(accountDeletionCheckProvider);
      AppSnack.info(context, l.deleteAccountChanged);
    } else if (code == ApiErrorCode.appleAuthorizationRefused) {
      AppSnack.info(context, l.deleteAccountAppleRefused);
    } else if (code == ApiErrorCode.appleRevokeUnavailable) {
      AppSnack.info(context, l.deleteAccountAppleUnavailable);
    } else if (code == ApiErrorCode.staffAccount) {
      AppSnack.info(context, l.deleteAccountStaff);
    } else {
      AppSnack.failure(context, error);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = L.of(context);
    final check = ref.watch(accountDeletionCheckProvider);
    final ready = check.value;
    final appleBlocked =
        ready != null && ready.appleAuthorizationRequired && !_canAskApple;
    final googleBlocked =
        ready != null &&
        ready.googleAuthorizationRequired &&
        !ref.read(socialSignInProvider).offersGoogle;
    final mayDelete =
        ready != null && ready.canDelete && !appleBlocked && !googleBlocked;

    return DismissKeyboardOnTap(
      child: AppScaffold(
        topBar: AppTopBar(title: l.deleteAccountTitle, showBack: true),
        body: AsyncView<AccountDeletionCheck>(
          value: check,
          onRetry: () => ref.invalidate(accountDeletionCheckProvider),
          loading: () => const Padding(
            padding: EdgeInsets.all(AppSpace.gutter),
            child: SkeletonDetail(),
          ),
          data: (value) => ListView(
            padding: AppScrollPadding.pageWithFooter(context),
            children: [
              _Explanation(),
              const SizedBox(height: AppSpace.lg),
              if (!value.canDelete)
                _Blockers(
                  blockers: value.blockers,
                  request: value.request ?? _savedRequest,
                  onRefresh: () {
                    setState(() => _savedRequest = null);
                    ref.invalidate(accountDeletionCheckProvider);
                  },
                )
              else if (googleBlocked)
                InfoNotice(
                  message: l.socialGoogleUnavailable,
                  icon: Icons.lock_outline_rounded,
                )
              else if (appleBlocked)
                _AppleElsewhere()
              else ...[
                if (value.googleAuthorizationRequired) ...[
                  InfoNotice(
                    message: l.deleteAccountGoogleNote,
                    icon: Icons.lock_outline_rounded,
                  ),
                  const SizedBox(height: AppSpace.lg),
                ],
                if (value.appleAuthorizationRequired) ...[
                  InfoNotice(
                    message: l.deleteAccountAppleNote,
                    icon: Icons.apple,
                  ),
                  const SizedBox(height: AppSpace.lg),
                ],
                if (value.passwordRequired)
                  AppTextField(
                    label: l.deleteAccountPasswordLabel,
                    helper: l.deleteAccountPasswordHelp,
                    controller: _password,
                    errorText: _passwordError,
                    isRequired: true,
                    enabled: !_busy,
                    obscureText: _obscure,
                    textInputAction: TextInputAction.done,
                    autofillHints: const [AutofillHints.password],
                    prefixIcon: Icons.lock_outline_rounded,
                    onChanged: (_) {
                      if (_passwordError != null) {
                        setState(() => _passwordError = null);
                      }
                    },
                    onSubmitted: (_) => _delete(value),
                    suffix: AppIconButton(
                      icon: _obscure
                          ? Icons.visibility_outlined
                          : Icons.visibility_off_outlined,
                      label: _obscure ? l.authShowPassword : l.authHidePassword,
                      onPressed: () => setState(() => _obscure = !_obscure),
                    ),
                  ),
              ],
            ],
          ),
        ),
        footer: mayDelete
            ? AppButton(
                label: l.deleteAccountAction,
                variant: AppButtonVariant.destructive,
                icon: Icons.delete_forever_outlined,
                isLoading: _busy,
                onPressed: _busy ? null : () => _delete(ready),
              )
            : null,
      ),
    );
  }
}

/// What deleting does and what stays.
class _Explanation extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final l = L.of(context);
    final c = context.colors;
    final text = Theme.of(context).textTheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(l.deleteAccountIntro, style: text.bodyLarge),
        const SizedBox(height: AppSpace.lg),
        SectionHeader(title: l.deleteAccountKeptTitle),
        Text(
          l.deleteAccountKeptBody,
          style: text.bodyMedium?.copyWith(color: c.textSecondary),
        ),
      ],
    );
  }
}

/// What has to be finished first, each worded with where to finish it.
class _Blockers extends StatelessWidget {
  const _Blockers({
    required this.blockers,
    required this.request,
    required this.onRefresh,
  });

  final List<AccountDeletionBlocker> blockers;
  final AccountDeletionRequest? request;
  final VoidCallback onRefresh;

  @override
  Widget build(BuildContext context) {
    final l = L.of(context);
    final text = Theme.of(context).textTheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (request != null) ...[
          _SavedRequestNotice(request: request!),
          const SizedBox(height: AppSpace.md),
        ],
        InfoNotice(
          title: l.deleteAccountBlockedTitle,
          message: l.deleteAccountBlockedBody,
          tone: StatusTone.action,
          icon: Icons.pending_actions_rounded,
        ),
        const SizedBox(height: AppSpace.md),
        for (final blocker in blockers)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: AppSpace.sm),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(
                  Icons.pending_outlined,
                  size: AppIconSize.medium,
                  color: context.colors.textTertiary,
                ),
                const SizedBox(width: AppSpace.md),
                Expanded(
                  child: Text(
                    _blockerLabel(l, blocker),
                    style: text.bodyMedium,
                  ),
                ),
              ],
            ),
          ),
        const SizedBox(height: AppSpace.md),
        AppButton(
          label: l.deleteAccountOpenDeliveries,
          variant: AppButtonVariant.secondary,
          icon: Icons.inventory_2_outlined,
          onPressed: () => context.goNamed(Routes.deliveries),
        ),
        const SizedBox(height: AppSpace.sm),
        AppButton(
          label: l.deleteAccountCheckAgain,
          variant: AppButtonVariant.tertiary,
          icon: Icons.refresh_rounded,
          onPressed: onRefresh,
        ),
      ],
    );
  }

  static String _blockerLabel(L l, AccountDeletionBlocker blocker) =>
      switch (blocker) {
        AccountDeletionBlocker.openDeliveries =>
          l.deleteAccountBlockerDeliveries,
        AccountDeletionBlocker.openDisputes => l.deleteAccountBlockerDisputes,
        AccountDeletionBlocker.pendingPayouts => l.deleteAccountBlockerPayouts,
        AccountDeletionBlocker.pendingRefunds => l.deleteAccountBlockerRefunds,
        AccountDeletionBlocker.openRequests => l.deleteAccountBlockerRequests,
        AccountDeletionBlocker.activeJourneys => l.deleteAccountBlockerJourneys,
        AccountDeletionBlocker.preservationOrder =>
          l.deleteAccountBlockerPreservation,
        AccountDeletionBlocker.unknown => l.deleteAccountBlockerOther,
      };
}

/// The saved request behind a blocked deletion, with its copyable reference.
class _SavedRequestNotice extends StatelessWidget {
  const _SavedRequestNotice({required this.request});

  final AccountDeletionRequest request;

  Future<void> _copy(BuildContext context) async {
    final l = L.of(context);
    await Clipboard.setData(ClipboardData(text: request.reference));
    if (context.mounted) {
      AppSnack.success(context, l.deleteAccountReferenceCopied);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = L.of(context);
    final date = LocaleFormats.dayMonth(
      Localizations.localeOf(context),
      request.requestedAt,
    );
    return InfoNotice(
      // Isolated left to right, so Arabic does not split the reference at its dash.
      message: l.deleteAccountRequestSaved(
        '\u2066${request.reference}\u2069',
        date,
      ),
      icon: Icons.bookmark_added_outlined,
      actionLabel: l.deleteAccountCopyReference,
      onAction: () => _copy(context),
    );
  }
}

/// An account that signs in with Apple, on a phone that cannot ask Apple.
class _AppleElsewhere extends ConsumerWidget {
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = L.of(context);
    final supportEmail = supportEmailOf(ref);
    return InfoNotice(
      title: l.deleteAccountAppleElsewhereTitle,
      message: l.deleteAccountAppleElsewhereBody,
      icon: Icons.apple,
      actionLabel: supportEmail == null ? null : l.actionContactSupport,
      onAction: supportEmail == null
          ? null
          : () => openSupportEmail(context, supportEmail),
    );
  }
}
