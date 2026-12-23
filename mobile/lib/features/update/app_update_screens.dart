/// "Update Wassla to continue", and the offer of a new version.
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/app_update.dart';
import '../../core/session/session.dart';
import '../../design/components/feedback.dart';
import '../../design/components/primitives.dart';
import '../../design/components/sheets.dart';
import '../../design/components/status.dart';
import '../../design/layout/app_scaffold.dart';
import '../../design/tokens.dart';
import '../../l10n/app_localizations.dart';
import '../auth/auth_header.dart';

/// The app, or only the update screen while the server refuses this build.
///
/// It stands in place of the router, so no route, sheet, link or notification
/// can bring a screen back over it.
class UpdateGate extends ConsumerWidget {
  const UpdateGate({required this.child, super.key});

  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) =>
      ref.watch(updateRequiredProvider).value ?? false
      ? const UpdateRequiredScreen()
      : child;
}

class UpdateRequiredScreen extends StatefulWidget {
  const UpdateRequiredScreen({super.key});

  @override
  State<UpdateRequiredScreen> createState() => _UpdateRequiredScreenState();
}

class _UpdateRequiredScreenState extends State<UpdateRequiredScreen> {
  bool _busy = false;
  bool _failed = false;

  Future<void> _update() async {
    setState(() {
      _busy = true;
      _failed = false;
    });
    final opened = await startAppUpdate();
    if (!mounted) return;
    setState(() {
      _busy = false;
      _failed = !opened;
    });
  }

  @override
  Widget build(BuildContext context) {
    final l = L.of(context);
    return AppScaffold(
      body: ListView(
        padding: AppScrollPadding.pageWithFooter(context, top: AppSpace.md),
        children: [
          AuthHeader(
            headline: l.updateRequiredTitle,
            subhead: l.updateRequiredBody,
            showBack: false,
            showMark: true,
          ),
          if (_failed)
            InfoNotice(
              message: l.updateOpenFailed,
              tone: StatusTone.bad,
              icon: Icons.error_outline_rounded,
            ),
        ],
      ),
      footer: AppButton(
        label: l.updateAction,
        isLoading: _busy,
        onPressed: _update,
      ),
    );
  }
}

/// Offers a new version once, when [child] (Home) is the screen on top: never
/// over a payment, a code or a form.
class UpdateOffer extends ConsumerStatefulWidget {
  const UpdateOffer({required this.child, super.key});

  final Widget child;

  @override
  ConsumerState<UpdateOffer> createState() => _UpdateOfferState();
}

class _UpdateOfferState extends ConsumerState<UpdateOffer> {
  bool _asked = false;

  Future<void> _offer(int build) async {
    if (!mounted || _asked) return;
    // Above the tab bar, and only when nothing else is there.
    final navigator = Navigator.of(context, rootNavigator: true);
    if (navigator.canPop()) return;
    _asked = true;
    final store = ref.read(tokenStoreProvider);
    if (!await store.claimUpdateOffer(build) || !navigator.mounted) return;
    final accepted = await showAppSheet<bool>(
      navigator.context,
      builder: (sheet) {
        final l = L.of(sheet);
        return AppSheet(
          title: l.updateOfferTitle,
          showClose: false,
          footer: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              AppButton(
                label: l.updateAction,
                onPressed: () => Navigator.of(sheet).pop(true),
              ),
              const SizedBox(height: AppSpace.sm),
              AppButton(
                label: l.actionNotNow,
                variant: AppButtonVariant.tertiary,
                onPressed: () => Navigator.of(sheet).pop(),
              ),
            ],
          ),
          child: SizedBox(
            width: double.infinity,
            child: Text(
              l.updateOfferBody,
              style: Theme.of(sheet).textTheme.bodyMedium?.copyWith(
                color: sheet.colors.textSecondary,
              ),
            ),
          ),
        );
      },
    );
    if (accepted != true) return;
    final opened = await startAppUpdate();
    if (!opened && mounted) {
      AppSnack.info(context, L.of(context).updateOpenFailed);
    }
  }

  @override
  Widget build(BuildContext context) {
    final build = ref.watch(availableUpdateProvider).value;
    // Off while another tab or page covers Home; coming back builds this again.
    if (build != null && !_asked && TickerMode.valuesOf(context).enabled) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _offer(build));
    }
    return widget.child;
  }
}
