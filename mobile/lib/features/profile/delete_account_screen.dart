/// Deleting the account from inside the app (App Store 5.1.1(v), Google Play
/// User Data).
///
/// The server decides everything (`/api/me/deletion`): what still has to be
/// finished, whether the password is asked, and whether Apple or Google has to
/// confirm. This screen shows that answer, collects the confirmation and, once
/// the server has deleted the account, clears the phone and lands on Home as a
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

  /// The 202 answer, kept until the member taps "Check again".
  AccountDeletionCheck? _confirmed;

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
      body: check.canDelete
          ? l.deleteAccountConfirmBody
          : l.deleteAccountConfirmOpenBody,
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
      final result = await ref
          .read(authRepositoryProvider)
          .deleteAccount(
            password: check.passwordRequired ? _password.text : null,
            appleAuthorizationCode: appleCode,
            googleIdToken: googleToken,
            finishOpen: !check.canDelete,
          );
      if (!mounted) return;
      if (result == null) {
        // The member's screens end with the account: the next ones open on
        // Home, which says the account was deleted.
        await ref.read(sessionProvider.notifier).accountDeleted();
      } else {
        _password.clear();
        setState(() => _confirmed = result);
        await ref.read(sessionProvider.notifier).refreshAccount();
      }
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
      // Something opened since the screen read the list: read it again.
      ref.invalidate(accountDeletionCheckProvider);
      AppSnack.info(context, l.deleteAccountChanged);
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

  void _refresh() {
    setState(() => _confirmed = null);
    ref.invalidate(accountDeletionCheckProvider);
  }

  @override
  Widget build(BuildContext context) {
    final l = L.of(context);
    final fetched = ref.watch(accountDeletionCheckProvider);
    final check = _confirmed != null ? AsyncData(_confirmed!) : fetched;
    final ready = check.value;
    final isConfirmed = ready?.request != null;
    final appleBlocked =
        ready != null && ready.appleAuthorizationRequired && !_canAskApple;
    final googleBlocked =
        ready != null &&
        ready.googleAuthorizationRequired &&
        !ref.read(socialSignInProvider).offersGoogle;
    final mayDelete =
        ready != null && !isConfirmed && !appleBlocked && !googleBlocked;

    return DismissKeyboardOnTap(
      child: AppScaffold(
        topBar: AppTopBar(
          title: isConfirmed
              ? l.deleteAccountBeingDeletedTitle
              : l.deleteAccountTitle,
          subtitle: isConfirmed ? null : l.deleteAccountSubtitle,
          showBack: true,
        ),
        body: AsyncView<AccountDeletionCheck>(
          value: check,
          onRetry: _refresh,
          loading: () => const Padding(
            padding: EdgeInsets.all(AppSpace.gutter),
            child: SkeletonDetail(),
          ),
          data: (value) => SingleChildScrollView(
            padding: mayDelete
                ? AppScrollPadding.pageWithFooter(context, top: AppSpace.sm)
                : AppScrollPadding.page(context, top: AppSpace.sm),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: value.request != null
                  ? [
                      _ConfirmedState(
                        request: value.request!,
                        blockers: value.blockers,
                        onRefresh: _refresh,
                      ),
                    ]
                  : [
                      if (!value.canDelete) ...[
                        InfoNotice(
                          title: l.deleteAccountBlockersTitle(
                            value.blockers.length,
                          ),
                          message:
                              '${_shortBlockersSentence(l, value.blockers, ar: Localizations.localeOf(context).languageCode == 'ar')} '
                              '${l.deleteAccountFinishAfter}',
                          tone: StatusTone.action,
                          icon: Icons.pending_actions_rounded,
                        ),
                        const SizedBox(height: AppSpace.md),
                      ],
                      const _LegalSummaryCard(),
                      const SizedBox(height: AppSpace.md),
                      if (googleBlocked)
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
                          const SizedBox(height: AppSpace.md),
                        ],
                        if (value.appleAuthorizationRequired) ...[
                          InfoNotice(
                            message: l.deleteAccountAppleNote,
                            icon: Icons.apple,
                          ),
                          const SizedBox(height: AppSpace.md),
                        ],
                        if (value.passwordRequired)
                          AppTextField(
                            label: l.deleteAccountPasswordLabel,
                            labelInside: true,
                            controller: _password,
                            errorText: _passwordError,
                            isRequired: true,
                            starred: false,
                            enabled: !_busy,
                            obscureText: _obscure,
                            textInputAction: TextInputAction.done,
                            autofillHints: const [AutofillHints.password],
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
                              label: _obscure
                                  ? l.authShowPassword
                                  : l.authHidePassword,
                              onPressed: () =>
                                  setState(() => _obscure = !_obscure),
                            ),
                          ),
                      ],
                    ],
            ),
          ),
        ),
        footer: mayDelete
            ? AppButton(
                label: l.deleteAccountAction,
                variant: AppButtonVariant.destructive,
                isLoading: _busy,
                onPressed: _busy ? null : () => _delete(ready),
              )
            : null,
      ),
    );
  }
}

/// Three rows carrying the full legal promise: right away, erased, kept.
class _LegalSummaryCard extends StatelessWidget {
  const _LegalSummaryCard();

  @override
  Widget build(BuildContext context) {
    final l = L.of(context);
    return AppRowCard(
      children: [
        _LegalRow(
          icon: Icons.visibility_off_outlined,
          title: l.deleteAccountRightAwayTitle,
          body: l.deleteAccountRightAwayBody,
        ),
        _LegalRow(
          icon: Icons.delete_outline_rounded,
          title: l.deleteAccountEraseTitle,
          body: l.deleteAccountEraseBody,
        ),
        _LegalRow(
          icon: Icons.lock_outline_rounded,
          title: l.deleteAccountKeepTitle,
          body: l.deleteAccountKeepBody,
        ),
      ],
    );
  }
}

class _LegalRow extends StatelessWidget {
  const _LegalRow({
    required this.icon,
    required this.title,
    required this.body,
  });

  final IconData icon;
  final String title;
  final String body;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final text = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: AppSpace.sm),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: 2),
            child: ConstrainedBox(
              constraints: const BoxConstraints(minWidth: 32),
              child: Icon(icon, size: AppIconSize.medium, color: c.textPrimary),
            ),
          ),
          const SizedBox(width: AppSpace.sm),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: text.titleSmall),
                const SizedBox(height: 2),
                Text(
                  body,
                  style: text.bodySmall?.copyWith(color: c.textSecondary),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

String _shortBlockerLabel(
  L l,
  AccountDeletionBlocker blocker,
) => switch (blocker) {
  AccountDeletionBlocker.openDeliveries =>
    l.deleteAccountBlockerShortDeliveries,
  AccountDeletionBlocker.openDisputes => l.deleteAccountBlockerShortDisputes,
  AccountDeletionBlocker.openProblems => l.deleteAccountBlockerShortProblems,
  AccountDeletionBlocker.pendingPayouts => l.deleteAccountBlockerShortPayouts,
  AccountDeletionBlocker.pendingRefunds => l.deleteAccountBlockerShortRefunds,
  AccountDeletionBlocker.pendingPayments => l.deleteAccountBlockerShortPayments,
  AccountDeletionBlocker.openRequests => l.deleteAccountBlockerShortRequests,
  AccountDeletionBlocker.activeJourneys => l.deleteAccountBlockerShortJourneys,
  AccountDeletionBlocker.preservationOrder =>
    l.deleteAccountBlockerShortPreservation,
  AccountDeletionBlocker.unknown => l.deleteAccountBlockerShortOther,
};

String _shortBlockersSentence(
  L l,
  List<AccountDeletionBlocker> blockers, {
  required bool ar,
}) {
  final items = [for (final b in blockers) _shortBlockerLabel(l, b)];
  final joined = switch (items.length) {
    0 => '',
    1 => items.single,
    2 => l.deleteAccountListPair(items[0], items[1]),
    _ => l.deleteAccountListLast(
      items.sublist(0, items.length - 1).join(ar ? '، ' : ', '),
      items.last,
    ),
  };
  if (joined.isEmpty) return '';
  final capitalized = joined[0].toUpperCase() + joined.substring(1);
  return '$capitalized.';
}

/// The confirmed deletion state: reference, remaining items, and support.
class _ConfirmedState extends StatelessWidget {
  const _ConfirmedState({
    required this.request,
    required this.blockers,
    required this.onRefresh,
  });

  final AccountDeletionRequest request;
  final List<AccountDeletionBlocker> blockers;
  final VoidCallback onRefresh;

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
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        InfoNotice(
          // Isolated left to right, so Arabic does not split the reference at its dash.
          message: l.deleteAccountConfirmedNotice(
            '\u2066${request.reference}\u2069',
            date,
          ),
          tone: StatusTone.action,
          icon: Icons.pending_actions_rounded,
          actionLabel: l.deleteAccountCopyReference,
          onAction: () => _copy(context),
        ),
        const SizedBox(height: AppSpace.md),
        if (blockers.isEmpty)
          InfoNotice(
            message: l.deleteAccountFinishingSoon,
            tone: StatusTone.good,
            icon: Icons.check_circle_outline_rounded,
          )
        else
          _BlockerList(blockers: blockers),
        const SizedBox(height: AppSpace.lg),
        AppButton(
          label: l.deleteAccountCheckAgain,
          variant: AppButtonVariant.secondary,
          icon: Icons.refresh_rounded,
          onPressed: onRefresh,
        ),
        const SizedBox(height: AppSpace.sm),
        const ContactSupportButton(),
      ],
    );
  }
}

/// What is still open, with next steps once deletion has been confirmed.
class _BlockerList extends StatelessWidget {
  const _BlockerList({required this.blockers});

  final List<AccountDeletionBlocker> blockers;

  @override
  Widget build(BuildContext context) {
    final l = L.of(context);
    return AppRowCard(
      children: [
        for (final blocker in blockers)
          AppRow(
            icon: Icons.pending_outlined,
            title: _blockerLabel(l, blocker),
            subtitle: _blockerStep(l, blocker),
            onTap: _blockerAction(context, blocker),
          ),
      ],
    );
  }

  static String _blockerLabel(
    L l,
    AccountDeletionBlocker blocker,
  ) => switch (blocker) {
    AccountDeletionBlocker.openDeliveries => l.deleteAccountBlockerDeliveries,
    AccountDeletionBlocker.openDisputes => l.deleteAccountBlockerDisputes,
    AccountDeletionBlocker.openProblems => l.deleteAccountBlockerProblems,
    AccountDeletionBlocker.pendingPayouts => l.deleteAccountBlockerPayouts,
    AccountDeletionBlocker.pendingRefunds => l.deleteAccountBlockerRefunds,
    AccountDeletionBlocker.pendingPayments => l.deleteAccountBlockerPayments,
    AccountDeletionBlocker.openRequests => l.deleteAccountBlockerRequests,
    AccountDeletionBlocker.activeJourneys => l.deleteAccountBlockerJourneys,
    AccountDeletionBlocker.preservationOrder =>
      l.deleteAccountBlockerPreservation,
    AccountDeletionBlocker.unknown => l.deleteAccountBlockerOther,
  };

  static String _blockerStep(
    L l,
    AccountDeletionBlocker blocker,
  ) => switch (blocker) {
    AccountDeletionBlocker.openDeliveries =>
      l.deleteAccountBlockerDeliveriesStep,
    AccountDeletionBlocker.openDisputes => l.deleteAccountBlockerDisputesStep,
    AccountDeletionBlocker.openProblems => l.deleteAccountBlockerProblemsStep,
    AccountDeletionBlocker.pendingPayouts => l.deleteAccountBlockerPayoutsStep,
    AccountDeletionBlocker.pendingRefunds => l.deleteAccountBlockerRefundsStep,
    AccountDeletionBlocker.pendingPayments =>
      l.deleteAccountBlockerPaymentsStep,
    AccountDeletionBlocker.openRequests => l.deleteAccountBlockerRequestsStep,
    AccountDeletionBlocker.activeJourneys => l.deleteAccountBlockerJourneysStep,
    AccountDeletionBlocker.preservationOrder =>
      l.deleteAccountBlockerPreservationStep,
    AccountDeletionBlocker.unknown => l.deleteAccountBlockerOtherStep,
  };

  static VoidCallback? _blockerAction(
    BuildContext context,
    AccountDeletionBlocker blocker,
  ) => switch (blocker) {
    AccountDeletionBlocker.openDeliveries ||
    AccountDeletionBlocker.openRequests => () => context.goParcels(),
    AccountDeletionBlocker.activeJourneys => () => context.goNamed(
      Routes.trips,
    ),
    AccountDeletionBlocker.preservationOrder => () => context.openSupport(),
    _ => null,
  };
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
