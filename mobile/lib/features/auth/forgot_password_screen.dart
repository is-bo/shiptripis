/// Password reset never reveals which addresses have accounts. After repeated
/// guesses, the server asks for a second code without confirming the first.
/// Retrying that challenge must preserve the original reset code.
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/router.dart';
import '../../core/api/api_exception.dart';
import '../../core/api/error_codes.dart';
import '../../core/session/session.dart';
import '../../design/components/codes.dart';
import '../../design/components/feedback.dart';
import '../../design/components/forms.dart';
import 'account_gate.dart';
import 'auth_header.dart';
import 'email_challenge_step.dart';
import '../../design/components/primitives.dart';
import '../../design/components/status.dart';
import '../../design/layout/app_scaffold.dart';
import '../../design/tokens.dart';
import '../../l10n/app_localizations.dart';

class ForgotPasswordScreen extends ConsumerStatefulWidget {
  const ForgotPasswordScreen({
    this.initialEmail,
    this.flow = AccountFlow.none,
    super.key,
  });

  final String? initialEmail;

  /// Inside the account moment this was opened from its sign-in, which is
  /// where a finished reset goes back to.
  final AccountFlow flow;

  @override
  ConsumerState<ForgotPasswordScreen> createState() =>
      _ForgotPasswordScreenState();
}

enum _Stage { request, confirm }

class _ForgotPasswordScreenState extends ConsumerState<ForgotPasswordScreen> {
  late final _email = TextEditingController(text: widget.initialEmail ?? '');
  final _code = TextEditingController();
  final _newPassword = TextEditingController();
  final _formKey = GlobalKey<FormState>();

  _Stage _stage = _Stage.request;
  bool _busy = false;
  bool _obscure = true;
  bool _challenged = false;
  String? _codeError;

  @override
  void dispose() {
    _email.dispose();
    _code.dispose();
    _newPassword.dispose();
    super.dispose();
  }

  Future<void> _requestCode() async {
    if (!(_formKey.currentState?.validate() ?? false)) return;
    setState(() => _busy = true);
    try {
      await ref
          .read(authRepositoryProvider)
          .requestPasswordReset(_email.text.trim());
      if (!mounted) return;
      setState(() => _stage = _Stage.confirm);
    } on ApiException catch (error) {
      if (!mounted) return;
      AppSnack.failure(context, error);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _resetPassword(String? emailCode) async {
    await ref
        .read(authRepositoryProvider)
        .confirmPasswordReset(
          email: _email.text.trim(),
          code: _code.text,
          newPassword: _newPassword.text,
          emailCode: emailCode,
        );
    if (!mounted) return;
    // The server ended every session on every device, so the only place to
    // go is sign-in.
    AppSnack.success(context, L.of(context).authResetDone);
    if (widget.flow.active) {
      context.pop();
    } else {
      context.goNamed(Routes.signIn);
    }
  }

  Future<void> _confirm() async {
    if (_busy) return;
    if (!(_formKey.currentState?.validate() ?? false)) return;
    final codeError = Validators.of(context).sixDigitCode(_code.text);
    if (codeError != null) {
      setState(() => _codeError = codeError);
      return;
    }
    setState(() {
      _busy = true;
      _codeError = null;
    });

    final l = L.of(context);
    try {
      await _resetPassword(null);
    } on ApiException catch (error) {
      if (!mounted) return;
      if (error.code == ApiErrorCode.emailChallengeRequired) {
        setState(() {
          _obscure = true;
          _challenged = true;
        });
        return;
      }
      setState(
        () => _codeError = error.kind == ApiFailureKind.validation
            ? l.codeIncorrect
            : describeFailure(context, error).body,
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = L.of(context);
    if (_challenged) {
      return EmailChallengeStep(
        explanation: l.authChallengeReset,
        submit: _resetPassword,
        onBack: () => setState(() => _challenged = false),
      );
    }
    final validators = Validators.of(context);
    final isRequest = _stage == _Stage.request;

    return DismissKeyboardOnTap(
      child: AppScaffold(
        body: Form(
          key: _formKey,
          // Every field stays built, so every field is checked.
          child: SingleChildScrollView(
            padding: AppScrollPadding.pageWithFooter(context, top: AppSpace.md),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                AuthHeader(
                  headline: l.authForgotHeadline,
                  subhead: l.authForgotSubhead,
                ),
                if (!isRequest) ...[
                  InfoNotice(
                    message: l.authResetCodeSent,
                    tone: StatusTone.progress,
                    icon: Icons.mark_email_read_outlined,
                  ),
                  const SizedBox(height: AppSpace.lg),
                ],
                AppTextField(
                  label: l.authEmail,
                  controller: _email,
                  isRequired: true,
                  starred: false,
                  enabled: isRequest,
                  keyboardType: TextInputType.emailAddress,
                  autofillHints: const [AutofillHints.email],
                  validator: validators.email,
                ),
                if (!isRequest) ...[
                  const SizedBox(height: AppSpace.md),
                  CodeEntryField(
                    controller: _code,
                    label: l.authResetCodeLabel,
                    length: 6,
                    errorText: _codeError,
                    enabled: !_busy,
                  ),
                  const SizedBox(height: AppSpace.lg),
                  AppTextField(
                    label: l.authNewPassword,
                    controller: _newPassword,
                    enabled: !_busy,
                    isRequired: true,
                    starred: false,
                    obscureText: _obscure,
                    autofillHints: const [AutofillHints.newPassword],
                    validator: validators.password,
                    hint: l.validationPasswordTooShort,
                    suffix: AppIconButton(
                      icon: _obscure
                          ? Icons.visibility_outlined
                          : Icons.visibility_off_outlined,
                      label: _obscure ? l.authShowPassword : l.authHidePassword,
                      onPressed: () => setState(() => _obscure = !_obscure),
                    ),
                  ),
                  AppButton(
                    label: l.authResendCode,
                    variant: AppButtonVariant.tertiary,
                    onPressed: _busy ? null : _requestCode,
                  ),
                ],
              ],
            ),
          ),
        ),
        footer: AppButton(
          label: isRequest ? l.authSendCode : l.actionConfirm,
          isLoading: _busy,
          onPressed: isRequest ? _requestCode : _confirm,
        ),
      ),
    );
  }
}
