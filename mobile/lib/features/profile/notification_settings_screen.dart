library;

import 'package:app_settings/app_settings.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/push/push_coordinator.dart';
import '../../core/push/push_messaging.dart';
import '../../core/session/session.dart';
import '../../data/repositories.dart';
import '../../design/components/feedback.dart';
import '../../design/components/navigation.dart';
import '../../design/components/primitives.dart';
import '../../design/components/status.dart';
import '../../design/layout/app_scaffold.dart';
import '../../design/tokens.dart';
import '../../domain/push.dart';
import '../../l10n/app_localizations.dart';

final pushPreferencesProvider = FutureProvider.autoDispose<PushPreferences>((
  ref,
) async {
  return ref.watch(pushRepositoryProvider).preferences();
});

class NotificationSettingsScreen extends ConsumerStatefulWidget {
  const NotificationSettingsScreen({super.key});

  @override
  ConsumerState<NotificationSettingsScreen> createState() =>
      _NotificationSettingsScreenState();
}

class _NotificationSettingsScreenState
    extends ConsumerState<NotificationSettingsScreen> {
  bool _saving = false;
  bool _requesting = false;

  /// "Not now" on the ask: the settings themselves, with the ask still there.
  bool _later = false;

  @override
  Widget build(BuildContext context) {
    final l = L.of(context);
    final runtime = ref.watch(pushCoordinatorProvider);
    // Someone without an account can still control this phone's permission,
    // which is the phone's own. What an account receives, and the device
    // registration that delivers it, come with signing in.
    final isGuest = ref.watch(isGuestProvider);
    final asks =
        runtime.available &&
        (runtime.permission == PushPermission.notDetermined ||
            runtime.permission == PushPermission.deniedRequestable);
    if (asks && !isGuest && !_later) {
      return _PushAsk(
        busy: _requesting,
        onTurnOn: _requestPermission,
        onLater: () => setState(() => _later = true),
      );
    }

    return AppScaffold(
      topBar: AppTopBar(title: l.profileNotificationSettings, showBack: true),
      body: ListView(
        padding: AppScrollPadding.page(context),
        children: [
          SectionHeader(title: l.pushPermissionHeading),
          _permissionNotice(context, runtime, isGuest: isGuest),
          const SizedBox(height: AppSpace.lg),
          if (isGuest)
            InfoNotice(
              message: l.pushGuestSignInNote,
              icon: Icons.person_outline_rounded,
            )
          else
            ..._preferenceSection(context),
        ],
      ),
    );
  }

  List<Widget> _preferenceSection(BuildContext context) {
    final l = L.of(context);
    final preferences = ref.watch(pushPreferencesProvider);
    return [
      SectionHeader(title: l.pushPreferencesHeading),
      Text(
        l.pushPreferencesBody,
        style: Theme.of(
          context,
        ).textTheme.bodyMedium?.copyWith(color: context.colors.textSecondary),
      ),
      const SizedBox(height: AppSpace.md),
      preferences.when(
        loading: () => const SkeletonDetail(),
        error: (error, _) => InlineFailure(
          error: error,
          onRetry: () => ref.invalidate(pushPreferencesProvider),
        ),
        data: (value) => AppRowCard(
          children: [
            _PreferenceRow(
              title: l.pushEssentialTitle,
              body: l.pushEssentialBody,
              value: value.essentialEnabled,
              onChanged: null,
            ),
            _PreferenceRow(
              title: l.pushMessagesTitle,
              body: l.pushMessagesBody,
              value: value.messagesEnabled,
              onChanged: _saving
                  ? null
                  : (enabled) => _update(messagesEnabled: enabled),
            ),
            _PreferenceRow(
              title: l.pushMarketplaceTitle,
              body: l.pushMarketplaceBody,
              value: value.marketplaceEnabled,
              onChanged: _saving
                  ? null
                  : (enabled) => _update(marketplaceEnabled: enabled),
            ),
          ],
        ),
      ),
    ];
  }

  Widget _permissionNotice(
    BuildContext context,
    PushRuntimeState runtime, {
    required bool isGuest,
  }) {
    final l = L.of(context);
    // Firebase starts just after the first frame; until it settles this is
    // the same neutral notice as a permission that has not been read yet.
    if (runtime.availability == PushAvailability.initializing) {
      return InfoNotice(
        message: l.pushPermissionBody,
        icon: Icons.notifications_none_rounded,
      );
    }
    if (!runtime.available) {
      final unconfigured =
          runtime.availability == PushAvailability.configurationIncomplete;
      // The in-app inbox is a member's, so a guest is not pointed to it.
      return InfoNotice(
        message: switch ((unconfigured, isGuest)) {
          (true, false) => l.pushPermissionUnavailable,
          (true, true) => l.pushPermissionUnavailableGuest,
          (false, false) => l.pushPermissionInitializationFailed,
          (false, true) => l.pushPermissionInitializationFailedGuest,
        },
        icon: Icons.notifications_off_outlined,
      );
    }
    return switch (runtime.permission) {
      PushPermission.authorized || PushPermission.provisional =>
        isGuest
            ? InfoNotice(
                message: l.pushPermissionEnabledGuest,
                tone: StatusTone.good,
                icon: Icons.notifications_active_outlined,
              )
            : _grantedNotice(runtime),
      PushPermission.deniedRequestable => _permissionAction(
        // The in-app inbox is a member's: a guest is told only how to retry.
        message: isGuest
            ? l.pushPermissionDeniedRequestableGuest
            : l.pushPermissionDeniedRequestable,
        label: l.pushEnableAction,
        onPressed: _requestPermission,
      ),
      PushPermission.settingsRequired => _permissionAction(
        message: l.pushPermissionDenied,
        label: l.pushOpenSettingsAction,
        onPressed: _openSettings,
        secondary: true,
      ),
      PushPermission.notDetermined => _permissionAction(
        message: l.pushPermissionBody,
        label: l.pushEnableAction,
        onPressed: _requestPermission,
      ),
      PushPermission.unavailable => InfoNotice(
        message: l.pushPermissionBody,
        icon: Icons.notifications_none_rounded,
      ),
    };
  }

  Widget _permissionAction({
    required String message,
    required String label,
    required VoidCallback onPressed,
    bool secondary = false,
  }) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      InfoNotice(message: message, icon: Icons.notifications_none_rounded),
      const SizedBox(height: AppSpace.md),
      AppButton(
        label: label,
        icon: secondary ? Icons.settings_outlined : Icons.notifications_active,
        variant: secondary
            ? AppButtonVariant.secondary
            : AppButtonVariant.primary,
        isLoading: _requesting,
        onPressed: _requesting ? null : onPressed,
      ),
    ],
  );

  Widget _grantedNotice(PushRuntimeState runtime) {
    final l = L.of(context);
    return switch (runtime.registration) {
      PushRegistrationState.registered => InfoNotice(
        message: l.pushPermissionEnabled,
        tone: StatusTone.good,
        icon: Icons.notifications_active_outlined,
      ),
      PushRegistrationState.failed => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          InfoNotice(
            message: l.pushRegistrationFailed,
            tone: StatusTone.waiting,
            icon: Icons.sync_problem_rounded,
          ),
          const SizedBox(height: AppSpace.md),
          AppButton(
            label: l.pushRetryRegistrationAction,
            variant: AppButtonVariant.secondary,
            icon: Icons.refresh_rounded,
            onPressed: () =>
                ref.read(pushCoordinatorProvider.notifier).retryRegistration(),
          ),
        ],
      ),
      PushRegistrationState.idle || PushRegistrationState.pending => InfoNotice(
        message: l.pushRegistrationPending,
        tone: StatusTone.progress,
        icon: Icons.sync_rounded,
      ),
    };
  }

  Future<void> _requestPermission() async {
    if (_requesting) return;
    setState(() => _requesting = true);
    try {
      // The dialog opens only while this screen is the one on top: a person
      // who pressed Back while the request was being prepared is elsewhere.
      await ref
          .read(pushCoordinatorProvider.notifier)
          .requestPermission(
            onScreen: () =>
                mounted && (ModalRoute.of(context)?.isCurrent ?? false),
          );
    } on Object catch (error) {
      if (mounted) AppSnack.failure(context, error);
    } finally {
      if (mounted) setState(() => _requesting = false);
    }
  }

  Future<void> _openSettings() async {
    if (_requesting) return;
    setState(() => _requesting = true);
    try {
      await AppSettings.openAppSettings(type: AppSettingsType.notification);
      if (mounted) {
        await ref.read(pushCoordinatorProvider.notifier).refreshPermission();
      }
    } on Object catch (error) {
      if (mounted) AppSnack.failure(context, error);
    } finally {
      if (mounted) setState(() => _requesting = false);
    }
  }

  Future<void> _update({
    bool? messagesEnabled,
    bool? marketplaceEnabled,
  }) async {
    setState(() => _saving = true);
    try {
      await ref
          .read(pushRepositoryProvider)
          .updatePreferences(
            messagesEnabled: messagesEnabled,
            marketplaceEnabled: marketplaceEnabled,
          );
      ref.invalidate(pushPreferencesProvider);
    } on Object catch (error) {
      if (mounted) AppSnack.failure(context, error);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }
}

/// Asked while this phone is silent: what would arrive, and the one button.
class _PushAsk extends StatelessWidget {
  const _PushAsk({
    required this.busy,
    required this.onTurnOn,
    required this.onLater,
  });

  final bool busy;
  final VoidCallback onTurnOn;
  final VoidCallback onLater;

  @override
  Widget build(BuildContext context) {
    final l = L.of(context);
    final c = context.colors;
    final text = Theme.of(context).textTheme;
    return AppScaffold(
      topBar: AppTopBar(
        title: l.profileNotificationSettings,
        showBack: true,
        showTitle: false,
      ),
      footer: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          AppButton(
            label: l.pushAskOn,
            icon: Icons.notifications_none_rounded,
            isLoading: busy,
            onPressed: busy ? null : onTurnOn,
          ),
          const SizedBox(height: AppSpace.xs),
          TextButton(onPressed: onLater, child: Text(l.actionNotNow)),
        ],
      ),
      body: ListView(
        padding: AppScrollPadding.pageWithFooter(context, top: AppSpace.lg),
        children: [
          // A sample of what arrives, not something that happened.
          ExcludeSemantics(
            child: AppCard(
              child: Row(
                children: [
                  Container(
                    width: AppSpace.minTapTarget,
                    height: AppSpace.minTapTarget,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: AppColorScheme.light.brand,
                      borderRadius: AppRadius.rMd,
                    ),
                    child: Image.asset(
                      'assets/branding/wassla-symbol-ivory.png',
                      width: AppIconSize.large + AppSpace.sm,
                    ),
                  ),
                  const SizedBox(width: AppSpace.md),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(l.pushAskSampleTitle, style: text.titleSmall),
                        Text(
                          l.pushAskSampleBody,
                          style: text.bodyMedium?.copyWith(
                            color: c.textSecondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: AppSpace.xxl),
          Semantics(
            header: true,
            child: Text(l.pushAskTitle, style: text.headlineLarge),
          ),
          const SizedBox(height: AppSpace.xs),
          Text(
            l.pushAskBody,
            style: text.bodyLarge?.copyWith(color: c.textSecondary),
          ),
          const SizedBox(height: AppSpace.xxl),
          AppRowCard(
            children: [
              AppRow(
                leading: const Icon(Icons.inventory_2_outlined),
                title: l.pushAskParcel,
                subtitle: l.pushAskParcelBody,
              ),
              AppRow(
                leading: const Icon(Icons.chat_bubble_outline_rounded),
                title: l.pushMessagesTitle,
                subtitle: l.pushAskMessagesBody,
              ),
              AppRow(
                leading: const Icon(Icons.shield_outlined),
                title: l.pushAskMoney,
                subtitle: l.pushAskMoneyBody,
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _PreferenceRow extends StatelessWidget {
  const _PreferenceRow({
    required this.title,
    required this.body,
    required this.value,
    required this.onChanged,
  });

  final String title;
  final String body;
  final bool value;
  final ValueChanged<bool>? onChanged;

  @override
  Widget build(BuildContext context) => SwitchListTile.adaptive(
    contentPadding: EdgeInsets.zero,
    title: Text(title, style: Theme.of(context).textTheme.titleSmall),
    subtitle: Padding(
      padding: const EdgeInsets.only(top: AppSpace.xs),
      child: Text(body),
    ),
    value: value,
    onChanged: onChanged,
  );
}
