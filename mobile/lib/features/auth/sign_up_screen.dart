/// Create an account.
///
/// Collects exactly what the server requires and nothing more. A wilaya is a
/// legacy optional profile hint, not an account prerequisite: actual V1
/// locations are collected on delivery requests and Journeys.
///
/// Server field errors land on the field that caused them: the API returns a
/// DRF field-error dict (`{"email": ["An account with this email already
/// exists."]}`), and [FieldErrorMap] routes each key to its input. Anything
/// unclaimed is shown above the form instead of being swallowed.
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/app_settings.dart';
import '../../app/router.dart';
import '../../core/api/api_exception.dart';
import '../../core/session/session.dart';
import '../../core/session/session_core.dart';
import '../../domain/communication_language.dart';
import 'account_gate.dart';
import 'auth_header.dart';
import 'social_sign_in_buttons.dart';
import '../../design/components/feedback.dart';
import '../../design/components/forms.dart';
import '../../design/components/primitives.dart';
import '../../design/components/status.dart';
import '../../design/layout/app_scaffold.dart';
import '../../design/tokens.dart';
import '../../l10n/app_localizations.dart';
import '../common/terms_check_tile.dart';

class SignUpScreen extends ConsumerStatefulWidget {
  const SignUpScreen({this.flow = AccountFlow.none, super.key});

  final AccountFlow flow;

  @override
  ConsumerState<SignUpScreen> createState() => _SignUpScreenState();
}

class _SignUpScreenState extends ConsumerState<SignUpScreen> {
  static const _claimedFields = {
    'full_name',
    'email',
    'password',
    'phone',
    'accept_terms',
  };

  final _formKey = GlobalKey<FormState>();
  final _termsKey = GlobalKey();
  final _fullName = TextEditingController();
  final _email = TextEditingController();
  final _password = TextEditingController();
  final _phone = TextEditingController();

  bool _obscure = true;
  bool _acceptedTerms = false;
  String? _termsError;
  FieldErrorMap _errors = const FieldErrorMap.empty();

  @override
  void dispose() {
    _fullName.dispose();
    _email.dispose();
    _password.dispose();
    _phone.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final formOk = _formKey.currentState?.validate() ?? false;
    if (!formOk) return;
    if (!_acceptedTerms) {
      setState(() => _termsError = L.of(context).authTermsRequired);
      final tile = _termsKey.currentContext;
      if (tile != null) {
        await Scrollable.ensureVisible(
          tile,
          alignment: 0.5,
          duration: const Duration(milliseconds: 200),
        );
      }
      return;
    }

    setState(() => _errors = const FieldErrorMap.empty());

    try {
      final signedIn = await ref
          .read(sessionProvider.notifier)
          .signUp(
            fullName: _fullName.text,
            email: _email.text,
            password: _password.text,
            phone: _phone.text,
            // The account has no stored preference yet, so the language this
            // form was filled in is the only honest answer for the first
            // email. It is a starting point, changeable in
            // Profile -> Language, and nothing after this ever overwrites it
            // from the interface setting.
            preferredLanguage: CommunicationLanguage.forLanguageCode(
              ref.read(effectiveLocaleProvider).languageCode,
            ),
          );
      if (!signedIn || !mounted) return;
      // The account exists but is unverified, and the server has already sent
      // a code. Taking the user straight there is the difference between an
      // email they act on and one they find a week later. Inside the account
      // moment, confirming (or leaving) that screen ends the flow.
      context.pushNamed(
        Routes.verifyEmail,
        queryParameters: {
          ...widget.flow.parameters,
          'email': _email.text.trim(),
        },
      );
    } on ApiException catch (error) {
      if (!mounted) return;
      final l = L.of(context);
      final fields = Map<String, List<String>>.of(error.fieldErrors);
      if (fields.containsKey('full_name')) {
        fields['full_name'] = [l.nameReserved];
      }
      setState(() {
        _errors = FieldErrorMap(fields);
        _termsError = _errors['accept_terms'];
      });
      if (_errors.isEmpty) AppSnack.failure(context, error);
    } on SessionNotSaved catch (error) {
      if (mounted) AppSnack.failure(context, error);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = L.of(context);
    final validators = Validators.of(context);
    final unclaimed = _errors.unclaimed(_claimedFields);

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
                  title: l.authSignUpTitle,
                  headline: l.authSignUpHeadline,
                ),
                if (unclaimed.isNotEmpty) ...[
                  InfoNotice(
                    message: unclaimed.join('\n'),
                    tone: StatusTone.bad,
                    icon: Icons.error_outline_rounded,
                  ),
                  const SizedBox(height: AppSpace.lg),
                ],
                SocialSignInButtons(
                  flow: widget.flow,
                  showOrDivider: true,
                  acceptTerms: _acceptedTerms,
                ),
                AppTextField(
                  label: l.authFullName,
                  controller: _fullName,
                  isRequired: true,
                  starred: false,
                  errorText: _errors['full_name'],
                  textCapitalization: TextCapitalization.words,
                  textInputAction: TextInputAction.next,
                  autofillHints: const [AutofillHints.name],
                  validator: validators.required,
                ),
                AppTextField(
                  label: l.authEmail,
                  controller: _email,
                  isRequired: true,
                  starred: false,
                  errorText: _errors['email'],
                  keyboardType: TextInputType.emailAddress,
                  textInputAction: TextInputAction.next,
                  autofillHints: const [AutofillHints.email],
                  validator: validators.email,
                ),
                AppTextField(
                  label: l.authPassword,
                  controller: _password,
                  isRequired: true,
                  starred: false,
                  errorText: _errors['password'],
                  obscureText: _obscure,
                  textInputAction: TextInputAction.next,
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
                AppTextField(
                  label: l.authPhone,
                  controller: _phone,
                  isRequired: true,
                  starred: false,
                  errorText: _errors['phone'],
                  keyboardType: TextInputType.phone,
                  textInputAction: TextInputAction.next,
                  autofillHints: const [AutofillHints.telephoneNumber],
                  validator: validators.required,
                ),
                const SizedBox(height: AppSpace.sm),
                TermsCheckTile(
                  key: _termsKey,
                  value: _acceptedTerms,
                  errorText: _termsError,
                  onChanged: (accepted) => setState(() {
                    _acceptedTerms = accepted;
                    if (accepted) _termsError = null;
                  }),
                ),
              ],
            ),
          ),
        ),
        footer: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            // The core's one busy state: no second attempt from any control.
            ListenableBuilder(
              listenable: ref.watch(sessionCoreProvider),
              builder: (context, _) => AppButton(
                label: l.authSignUp,
                isLoading: ref.read(sessionCoreProvider).busy,
                onPressed: _submit,
              ),
            ),
            const SizedBox(height: AppSpace.sm),
            AppButton(
              label: l.authHaveAccount,
              variant: AppButtonVariant.tertiary,
              onPressed: () => context.pushReplacementNamed(
                Routes.signIn,
                queryParameters: widget.flow.parameters,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
