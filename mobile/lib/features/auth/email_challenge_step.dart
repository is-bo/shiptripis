import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/api/api_exception.dart';
import '../../core/api/error_codes.dart';
import '../../core/session/session_core.dart';
import '../../design/components/codes.dart';
import '../../design/components/feedback.dart';
import '../../design/components/forms.dart';
import '../../design/components/primitives.dart';
import '../../design/layout/app_scaffold.dart';
import '../../design/tokens.dart';
import '../../l10n/app_localizations.dart';
import 'auth_header.dart';

/// Keep the original credentials on their form. A resend repeats the same
/// request without the extra code, never the password-reset request step.
class EmailChallengeStep extends StatefulWidget {
  const EmailChallengeStep({
    required this.explanation,
    required this.submit,
    required this.onBack,
    super.key,
  });

  final String explanation;
  final Future<void> Function(String? emailCode) submit;
  final VoidCallback onBack;

  @override
  State<EmailChallengeStep> createState() => _EmailChallengeStepState();
}

class _EmailChallengeStepState extends State<EmailChallengeStep> {
  final _code = TextEditingController();
  late Timer _cooldown;
  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _startCooldown();
  }

  void _startCooldown() {
    _cooldown = Timer(const Duration(minutes: 1), () => setState(() {}));
  }

  @override
  void dispose() {
    _cooldown.cancel();
    _code.dispose();
    super.dispose();
  }

  Future<void> _submit({bool resend = false}) async {
    if (_busy || (resend && _cooldown.isActive)) return;
    if (!resend) {
      final error = Validators.of(context).sixDigitCode(_code.text);
      if (error != null) {
        setState(() => _error = error);
        return;
      }
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await widget.submit(resend ? null : _code.text);
    } on ApiException catch (error) {
      if (!mounted) return;
      if (error.code == ApiErrorCode.emailChallengeRequired) {
        _code.clear();
        _cooldown.cancel();
        _startCooldown();
      } else if (error.code == ApiErrorCode.emailChallengeInvalid) {
        _error = L.of(context).authChallengeInvalid;
      } else {
        _error = describeFailure(context, error).body;
      }
    } on SessionNotSaved catch (error) {
      if (mounted) _error = describeFailure(context, error).body;
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = L.of(context);
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && !_busy) widget.onBack();
      },
      child: DismissKeyboardOnTap(
        child: AppScaffold(
          body: ListView(
            padding: AppScrollPadding.pageWithFooter(context, top: AppSpace.md),
            children: [
              AuthHeader(
                headline: l.authChallengeTitle,
                subhead: widget.explanation,
              ),
              CodeEntryField(
                controller: _code,
                label: l.authChallengeCode,
                length: 6,
                errorText: _error,
                enabled: !_busy,
                onSubmitted: (_) => _submit(),
              ),
              const SizedBox(height: AppSpace.md),
              if (_cooldown.isActive)
                HintLine(
                  text: l.authChallengeWait,
                  icon: Icons.schedule_rounded,
                )
              else
                AppButton(
                  label: l.authResendCode,
                  variant: AppButtonVariant.tertiary,
                  onPressed: _busy ? null : () => _submit(resend: true),
                ),
            ],
          ),
          footer: AppButton(
            label: l.actionConfirm,
            isLoading: _busy,
            onPressed: _submit,
          ),
        ),
      ),
    );
  }
}
