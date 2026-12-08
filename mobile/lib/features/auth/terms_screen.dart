/// "One last step": accepting the Terms, with the 18-or-older declaration.
///
/// The router's one redirect holds a signed-in member whose account has not
/// accepted the published Terms here, from anywhere a new action could start.
/// It has no back button and cannot be popped: the way out is the box and
/// Accept, or signing out. Accepting calls `POST /api/me/terms`; the server's
/// answer is the member payload, and once the session account says accepted
/// the same redirect lets the member go on to the place or task that opened
/// this screen.
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/router.dart';
import '../../core/session/session.dart';
import '../../core/session/session_core.dart';
import '../../design/components/feedback.dart';
import '../../design/components/primitives.dart';
import '../../design/components/status.dart';
import '../../design/layout/app_scaffold.dart';
import '../../design/tokens.dart';
import '../../l10n/app_localizations.dart';
import '../common/terms_check_tile.dart';
import 'auth_header.dart';

class TermsScreen extends ConsumerStatefulWidget {
  const TermsScreen({super.key});

  @override
  ConsumerState<TermsScreen> createState() => _TermsScreenState();
}

class _TermsScreenState extends ConsumerState<TermsScreen> {
  bool _accepted = false;
  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    // A guest can only reach this by a link. There is nobody to record the
    // acceptance for, so Home is where they belong.
    if (ref.read(accountProvider) == null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) context.go(Routes.home);
      });
    }
  }

  Future<void> _accept() async {
    if (_busy || !_accepted) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await ref.read(sessionProvider.notifier).acceptTerms();
      // The account now says accepted; the router's redirect takes over.
    } on Object catch (error) {
      if (mounted) {
        setState(() => _error = describeFailure(context, error).body);
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _signOut() async {
    try {
      await ref.read(sessionProvider.notifier).signOut();
      if (mounted) context.go(Routes.home);
    } on SessionNotSaved catch (error) {
      if (mounted) AppSnack.failure(context, error);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = L.of(context);
    final c = context.colors;

    return PopScope(
      canPop: false,
      child: AppScaffold(
        body: ListView(
          padding: AppScrollPadding.pageWithFooter(context, top: AppSpace.md),
          children: [
            AuthHeader(
              stamp: l.authTermsStamp,
              headline: l.authTermsHeadline,
              subhead: l.authTermsBody,
              stampColor: c.brandInk,
              showBack: false,
            ),
            if (_error != null) ...[
              InfoNotice(
                message: _error!,
                tone: StatusTone.bad,
                icon: Icons.error_outline_rounded,
              ),
              const SizedBox(height: AppSpace.lg),
            ],
            TermsCheckTile(
              value: _accepted,
              onChanged: (accepted) => setState(() {
                _accepted = accepted;
                _error = null;
              }),
            ),
          ],
        ),
        footer: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            AppButton(
              label: l.authTermsAccept,
              isLoading: _busy,
              onPressed: _busy || !_accepted ? null : _accept,
            ),
            const SizedBox(height: AppSpace.sm),
            AppButton(
              label: l.authSignOut,
              variant: AppButtonVariant.tertiary,
              onPressed: _busy ? null : _signOut,
            ),
          ],
        ),
      ),
    );
  }
}
