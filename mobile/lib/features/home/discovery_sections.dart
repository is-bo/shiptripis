/// The one-time offer of a public profile that Home may carry.
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/discovery_state.dart';
import '../../design/components/feedback.dart';
import '../../design/components/primitives.dart';
import '../../design/tokens.dart';
import '../../domain/public_discovery.dart';
import '../../l10n/app_localizations.dart';
import '../discovery/discovery_actions.dart';
import '../discovery/discovery_widgets.dart';

// ---------------------------------------------------------------------------
// Opt-in
// ---------------------------------------------------------------------------

/// The one-time card that offers a public profile (spec 4.3).
///
/// The server decides when it shows (`show_prompt`): profiles on, the member
/// has not chosen yet, is not hidden and has not said "Not now". It previews
/// the exact card others would see. A failed read simply leaves it out; it is
/// an offer, not content the page owes anyone.
class ProfileOptInCard extends ConsumerStatefulWidget {
  const ProfileOptInCard({super.key});

  @override
  ConsumerState<ProfileOptInCard> createState() => _ProfileOptInCardState();
}

class _ProfileOptInCardState extends ConsumerState<ProfileOptInCard> {
  bool _busy = false;

  Future<void> _choose({required bool show}) async {
    final l = L.of(context);
    setState(() => _busy = true);
    final controller = ref.read(ownProfileProvider.notifier);
    try {
      await (show
          ? controller.setDiscoverable(true)
          : controller.dismissPrompt());
      if (mounted && show) AppSnack.success(context, l.publicProfileOn);
    } on Object catch (error) {
      if (!mounted) return;
      AppSnack.failure(
        context,
        error,
        fallback: discoveryFailureMessage(context, error),
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = L.of(context);
    final c = context.colors;
    final text = Theme.of(context).textTheme;
    final profile = ref.watch(ownProfileProvider).ofCurrentAccount.value;
    if (profile == null ||
        !profile.showPrompt ||
        profile.state == OwnProfileState.disabled) {
      return const SizedBox.shrink();
    }

    return Padding(
      padding: const EdgeInsets.only(top: AppSpace.lg),
      child: AppCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(l.optInTitle, style: text.titleSmall),
            const SizedBox(height: AppSpace.xs),
            Text(
              l.optInBody,
              style: text.bodyMedium?.copyWith(color: c.textSecondary),
            ),
            const SizedBox(height: AppSpace.md),
            Text(
              l.optInPreviewLabel,
              style: text.bodyMedium?.copyWith(color: c.textSecondary),
            ),
            const SizedBox(height: AppSpace.xs),
            ProfileTile(card: profile.card, width: null, onTap: null),
            const SizedBox(height: AppSpace.lg),
            AppButton(
              label: l.optInShow,
              // Home keeps one primary action, and this offer is not it.
              variant: AppButtonVariant.secondary,
              isLoading: _busy,
              onPressed: _busy ? null : () => _choose(show: true),
            ),
            const SizedBox(height: AppSpace.sm),
            AppButton(
              label: l.optInNotNow,
              variant: AppButtonVariant.tertiary,
              onPressed: _busy ? null : () => _choose(show: false),
            ),
          ],
        ),
      ),
    );
  }
}
