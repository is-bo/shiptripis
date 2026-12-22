/// Profile → Public profile.
///
/// Public profiles are **off by default** (spec 4.3). This screen is where the
/// choice lives and where it can be changed at any time. The title says where
/// it stands, one line under the switch says what turning it on shows, and the
/// button at the bottom opens the very card other people would see: the
/// server's own answer, never a local imitation, so consent is informed rather
/// than assumed.
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/discovery_state.dart';
import '../../app/router.dart';
import '../../design/components/feedback.dart';
import '../../design/components/navigation.dart';
import '../../design/components/primitives.dart';
import '../../design/components/route.dart';
import '../../design/components/sheets.dart';
import '../../design/components/status.dart';
import '../../design/layout/app_scaffold.dart';
import '../../design/tokens.dart';
import '../../domain/public_discovery.dart';
import '../../l10n/app_localizations.dart';
import 'discovery_actions.dart';
import 'discovery_widgets.dart';
import 'person_screen.dart';

/// The most usual routes a profile can show. The server enforces the same
/// limit; the client uses it only to stop offering "Add" at the ceiling.
const maxUsualRoutes = 3;

class PublicProfileScreen extends ConsumerStatefulWidget {
  const PublicProfileScreen({super.key});

  @override
  ConsumerState<PublicProfileScreen> createState() =>
      _PublicProfileScreenState();
}

class _PublicProfileScreenState extends ConsumerState<PublicProfileScreen> {
  bool _busy = false;

  Future<void> _write(
    Future<void> Function(OwnProfileController c) action,
  ) async {
    setState(() => _busy = true);
    try {
      await action(ref.read(ownProfileProvider.notifier));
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

  Future<PlaceRef?> _pickCity(String title) async {
    final place = await context.pickCanonicalPlace(title: title);
    return place == null ? null : PlaceRef.fromCanonical(place);
  }

  Future<void> _addRoute(OwnProfile profile) async {
    final l = L.of(context);
    final origin = await _pickCity(l.publicRouteFrom);
    if (origin == null || !mounted) return;
    final destination = await _pickCity(l.publicRouteTo);
    if (destination == null || !mounted) return;
    await _write(
      (controller) => controller.setUsualRoutes([
        for (final route in profile.usualRoutes)
          (
            originPlaceId: route.origin.placeId,
            destinationPlaceId: route.destination.placeId,
          ),
        (
          originPlaceId: origin.placeId,
          destinationPlaceId: destination.placeId,
        ),
      ]),
    );
  }

  Future<void> _removeRoute(OwnProfile profile, int index) => _write(
    (controller) => controller.setUsualRoutes([
      for (final (i, route) in profile.usualRoutes.indexed)
        if (i != index)
          (
            originPlaceId: route.origin.placeId,
            destinationPlaceId: route.destination.placeId,
          ),
    ]),
  );

  @override
  Widget build(BuildContext context) {
    final l = L.of(context);
    final profile = ref.watch(ownProfileProvider);
    final own = switch (profile.value) {
      final own? when own.state != OwnProfileState.disabled => own,
      _ => null,
    };

    return AppScaffold(
      topBar: AppTopBar(
        title: own == null
            ? l.profilePublicAndRoutes
            : own.state == OwnProfileState.visible
            ? l.publicTitleOn
            : l.publicTitleOff,
        showBack: true,
      ),
      footer: own == null
          ? null
          : AppButton(
              label: l.publicPreviewAction,
              icon: Icons.visibility_outlined,
              variant: AppButtonVariant.outline,
              onPressed: () => showAppSheet<void>(
                context,
                builder: (_) => const _PreviewSheet(),
              ),
            ),
      body: DiscoverySection<OwnProfile>(
        value: profile,
        onRetry: () => ref.invalidate(ownProfileProvider),
        skeleton: ListView(
          padding: AppScrollPadding.page(context),
          children: const [SkeletonDetail()],
        ),
        data: (data) => data.state == OwnProfileState.disabled
            ? AppEmptyState(
                title: l.discoveryProfilesOffTitle,
                body: l.discoveryProfilesOff,
                icon: Icons.pause_circle_outline_rounded,
              )
            : _content(context, data),
      ),
    );
  }

  Widget _content(BuildContext context, OwnProfile profile) {
    final l = L.of(context);
    final c = context.colors;
    final text = Theme.of(context).textTheme;

    return ListView(
      padding: AppScrollPadding.pageWithFooter(context),
      children: [
        AppCard(
          padding: const EdgeInsets.symmetric(
            horizontal: AppSpace.lg,
            vertical: AppSpace.sm,
          ),
          child: MergeSemantics(
            child: Row(
              children: [
                Icon(
                  Icons.visibility_outlined,
                  size: AppIconSize.large,
                  color: c.textPrimary,
                ),
                const SizedBox(width: AppSpace.lg),
                Expanded(
                  child: Text(l.publicShowSwitch, style: text.titleSmall),
                ),
                Switch.adaptive(
                  value: profile.isDiscoverable,
                  onChanged: _busy
                      ? null
                      : (value) => _write((ctl) => ctl.setDiscoverable(value)),
                ),
              ],
            ),
          ),
        ),
        if (profile.state == OwnProfileState.hidden) ...[
          const SizedBox(height: AppSpace.md),
          InfoNotice(
            message: l.publicHiddenNotice,
            icon: Icons.info_outline_rounded,
          ),
        ],
        const SizedBox(height: AppSpace.md),
        HintLine(text: l.publicShownBody),
        SectionHeader(title: l.publicRoutesTitle),
        if (profile.usualRoutes.isNotEmpty)
          AppRowCard(
            children: [
              for (final (index, route) in profile.usualRoutes.indexed)
                Row(
                  children: [
                    Expanded(
                      child: RouteSummary(
                        from: route.origin.label,
                        to: route.destination.label,
                        fromCountry: route.origin.countryCode,
                        toCountry: route.destination.countryCode,
                      ),
                    ),
                    AppIconButton(
                      icon: Icons.close_rounded,
                      label: l.publicRouteRemove(
                        l.usualRoutePair(
                          route.origin.label,
                          route.destination.label,
                        ),
                      ),
                      onPressed: _busy
                          ? null
                          : () => _removeRoute(profile, index),
                    ),
                  ],
                ),
            ],
          ),
        if (profile.usualRoutes.length < maxUsualRoutes)
          AppButton(
            label: l.publicRouteAdd,
            icon: Icons.add_rounded,
            variant: AppButtonVariant.tertiary,
            isLoading: _busy,
            onPressed: _busy ? null : () => _addRoute(profile),
          )
        else
          Padding(
            padding: const EdgeInsets.only(top: AppSpace.md),
            child: HintLine(text: l.publicRoutesLimit),
          ),
        const SizedBox(height: AppSpace.sm),
        InfoNotice(
          title: l.publicNeverTitle,
          message: l.publicNeverBody,
          tone: StatusTone.good,
          icon: Icons.lock_outline_rounded,
        ),
      ],
    );
  }
}

/// The card other people see, or would see.
class _PreviewSheet extends ConsumerWidget {
  const _PreviewSheet();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = L.of(context);
    final profile = ref.watch(ownProfileProvider).value;
    if (profile == null) return const SizedBox.shrink();
    final visible = profile.state == OwnProfileState.visible;
    return AppSheet(
      title: l.publicShownTitle,
      subtitle: visible ? l.publicPreviewVisible : l.publicPreviewHidden,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          PublicProfileFace(card: profile.card),
          const SizedBox(height: AppSpace.lg),
          if (profile.card.usualRoutes.isEmpty)
            Text(
              l.profileNoUsualRoutes,
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                color: context.colors.textSecondary,
              ),
            )
          else
            AppRowCard(
              children: [
                for (final route in profile.card.usualRoutes)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: AppSpace.md),
                    child: RouteSummary(
                      from: route.origin.label,
                      to: route.destination.label,
                      fromCountry: route.origin.countryCode,
                      toCountry: route.destination.countryCode,
                    ),
                  ),
              ],
            ),
          if (!visible) ...[
            const SizedBox(height: AppSpace.lg),
            HintLine(text: l.publicHiddenEffect),
          ],
        ],
      ),
    );
  }
}
