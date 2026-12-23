/// Contact support: the chat for members, email for visitors whose screen
/// still offers it. The address comes from the server (`GET /api/support`);
/// until it has loaded, or while it cannot be reached, [supportEmailProvider]
/// is null and the email offer disappears.
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../app/app_state.dart';
import '../../app/router.dart';
import '../../core/session/session.dart';
import '../../design/components/feedback.dart';
import '../../design/components/primitives.dart';
import '../../l10n/app_localizations.dart';

/// Opens a new email to support.
Future<void> openSupportEmail(BuildContext context, String email) async {
  final l = L.of(context);
  final uri = Uri.parse(
    'mailto:$email?subject=${Uri.encodeComponent(l.supportEmailSubject)}',
  );
  var opened = false;
  try {
    opened = await launchUrl(uri);
  } on Object {
    opened = false;
  }
  if (!opened && context.mounted) {
    AppSnack.info(context, l.supportEmailFailed(email));
  }
}

/// The support address, or null when there is none to offer yet (still
/// loading, or unreachable).
String? supportEmailOf(WidgetRef ref) => ref.watch(supportEmailProvider).value;

/// A support action as a button: opens the chat for a signed-in member, and
/// the email for a visitor while the server has an address.
class ContactSupportButton extends ConsumerWidget {
  const ContactSupportButton({
    this.dealId,
    this.variant = AppButtonVariant.tertiary,
    super.key,
  });

  final int? dealId;
  final AppButtonVariant variant;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final signedIn = ref.watch(accountProvider) != null;
    final email = signedIn ? null : supportEmailOf(ref);
    if (!signedIn && email == null) return const SizedBox.shrink();
    return AppButton(
      label: L.of(context).actionContactSupport,
      icon: Icons.support_agent_rounded,
      variant: variant,
      onPressed: signedIn
          ? () => context.openSupport(dealId: dealId)
          : () => openSupportEmail(context, email!),
    );
  }
}
