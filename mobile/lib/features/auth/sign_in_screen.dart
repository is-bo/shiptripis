/// Keep sign-in failures generic. After repeated guesses the server shows
/// the same challenge for correct and incorrect credentials, so the screen
/// must never claim a new code was sent.
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/router.dart';
import '../../core/api/api_exception.dart';
import '../../core/api/error_codes.dart';
import '../../core/session/session.dart';
import '../../core/session/session_core.dart';
import 'account_gate.dart';
import 'auth_header.dart';
import 'email_challenge_step.dart';
import 'social_sign_in_buttons.dart';
import '../../design/components/feedback.dart';
import '../../design/components/forms.dart';
import '../../design/components/primitives.dart';
import '../../design/components/status.dart';
import '../../design/layout/app_scaffold.dart';
import '../../design/tokens.dart';
import '../../l10n/app_localizations.dart';

class SignInScreen extends ConsumerStatefulWidget {
  const SignInScreen({this.flow = AccountFlow.none, super.key});

  final AccountFlow flow;

  @override
  ConsumerState<SignInScreen> createState() => _SignInScreenState();
}

class _SignInScreenState extends ConsumerState<SignInScreen> {
  final _formKey = GlobalKey<FormState>();
  final _email = TextEditingController();
  final _password = TextEditingController();
  final _passwordFocus = FocusNode();

  bool _obscure = true;
  bool _challenged = false;
  String? _formError;

  @override
  void dispose() {
    _email.dispose();
    _password.dispose();
    _passwordFocus.dispose();
    super.dispose();
  }

  Future<void> _signIn(String? emailCode) async {
    final signedIn = await ref
        .read(sessionProvider.notifier)
        .signIn(
          email: _email.text,
          password: _password.text,
          emailCode: emailCode,
        );
    if (signedIn && mounted) finishSignIn(context, widget.flow);
  }

  Future<void> _submit() async {
    if (!(_formKey.currentState?.validate() ?? false)) return;
    setState(() => _formError = null);

    final l = L.of(context);
    final email = _email.text;
    final password = _password.text;
    try {
      await _signIn(null);
    } on ApiException catch (error) {
      if (!mounted) return;
      if (error.code == ApiErrorCode.emailChallengeRequired) {
        // The member may have edited the form while the request was in flight.
        if (_email.text != email || _password.text != password) return;
        setState(() {
          _obscure = true;
          _challenged = true;
        });
        return;
      }
      setState(() {
        _formError = switch (error.kind) {
          ApiFailureKind.validation ||
          ApiFailureKind.unauthenticated => l.authInvalidCredentials,
          _ => describeFailure(context, error).body,
        };
      });
    } on SessionNotSaved catch (error) {
      if (mounted) {
        setState(() => _formError = describeFailure(context, error).body);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = L.of(context);
    if (_challenged) {
      return EmailChallengeStep(
        explanation: l.authChallengeSignIn,
        submit: _signIn,
        onBack: () => setState(() => _challenged = false),
      );
    }
    final validators = Validators.of(context);
    final session = ref.watch(sessionProvider);
    final expired = session is SessionSignedOut && session.becauseExpired;

    return DismissKeyboardOnTap(
      child: AppScaffold(
        body: Form(
          key: _formKey,
          // Every field stays built, so every field is checked.
          child: SingleChildScrollView(
            padding: AppScrollPadding.page(context, top: AppSpace.md),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                AuthHeader(
                  headline: l.authSignInHeadline,
                  subhead: l.authSignInSubhead,
                  showMark: true,
                ),
                if (expired && _formError == null) ...[
                  InfoNotice(
                    title: l.stateSessionExpiredTitle,
                    message: l.stateSessionExpiredBody,
                    tone: StatusTone.waiting,
                    icon: Icons.logout_rounded,
                  ),
                  const SizedBox(height: AppSpace.lg),
                ],
                if (_formError != null) ...[
                  InfoNotice(
                    message: _formError!,
                    tone: StatusTone.bad,
                    icon: Icons.error_outline_rounded,
                  ),
                  const SizedBox(height: AppSpace.lg),
                ],
                SocialSignInButtons(flow: widget.flow, showOrDivider: true),
                AppTextField(
                  label: l.authEmail,
                  controller: _email,
                  isRequired: true,
                  starred: false,
                  keyboardType: TextInputType.emailAddress,
                  textInputAction: TextInputAction.next,
                  autofillHints: const [AutofillHints.username],
                  validator: validators.email,
                  onSubmitted: (_) => _passwordFocus.requestFocus(),
                ),
                AppTextField(
                  label: l.authPassword,
                  controller: _password,
                  focusNode: _passwordFocus,
                  isRequired: true,
                  starred: false,
                  obscureText: _obscure,
                  textInputAction: TextInputAction.done,
                  autofillHints: const [AutofillHints.password],
                  validator: validators.required,
                  onSubmitted: (_) => _submit(),
                  suffix: AppIconButton(
                    icon: _obscure
                        ? Icons.visibility_outlined
                        : Icons.visibility_off_outlined,
                    label: _obscure ? l.authShowPassword : l.authHidePassword,
                    onPressed: () => setState(() => _obscure = !_obscure),
                  ),
                ),
                Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: TextButton(
                    style: TextButton.styleFrom(
                      padding: EdgeInsets.zero,
                      foregroundColor: context.colors.info,
                    ),
                    onPressed: () => context.pushNamed(
                      Routes.forgotPassword,
                      queryParameters: {
                        ...widget.flow.parameters,
                        if (_email.text.trim().isNotEmpty)
                          'email': _email.text.trim(),
                      },
                    ),
                    child: Text(l.authForgotPassword),
                  ),
                ),
                const SizedBox(height: AppSpace.lg),
                // The core's one busy state: no second attempt from any control.
                ListenableBuilder(
                  listenable: ref.watch(sessionCoreProvider),
                  builder: (context, _) => AppButton(
                    label: l.authSignIn,
                    isLoading: ref.read(sessionCoreProvider).busy,
                    onPressed: _submit,
                  ),
                ),
                const SizedBox(height: AppSpace.sm),
                AppButton(
                  label: l.authSignUpTitle,
                  variant: AppButtonVariant.tertiary,
                  onPressed: () => context.pushReplacementNamed(
                    Routes.signUp,
                    queryParameters: widget.flow.parameters,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
