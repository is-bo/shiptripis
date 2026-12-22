/// Light, dark, or whatever the phone is doing.
///
/// The app starts light until the person chooses (see [ThemeModeController]);
/// "Match device" stays offered for those who want the system setting to
/// decide, including when they change it later.
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/app_settings.dart';
import '../../design/components/navigation.dart';
import '../../design/components/primitives.dart';
import '../../design/layout/app_scaffold.dart';
import '../../design/tokens.dart';
import '../../l10n/app_localizations.dart';

class AppearanceScreen extends ConsumerWidget {
  const AppearanceScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = L.of(context);
    final c = context.colors;
    final mode = ref.watch(themeModeProvider);

    final options = <({ThemeMode mode, String label, IconData icon})>[
      (
        mode: ThemeMode.system,
        label: l.profileAppearanceSystem,
        icon: Icons.brightness_auto_rounded,
      ),
      (
        mode: ThemeMode.light,
        label: l.profileAppearanceLight,
        icon: Icons.light_mode_rounded,
      ),
      (
        mode: ThemeMode.dark,
        label: l.profileAppearanceDark,
        icon: Icons.dark_mode_rounded,
      ),
    ];

    return AppScaffold(
      topBar: AppTopBar(title: l.profileAppearance, showBack: true),
      body: ListView(
        padding: AppScrollPadding.page(context),
        children: [
          AppRowCard(
            children: [
              for (final option in options)
                Semantics(
                  button: true,
                  selected: option.mode == mode,
                  label: option.label,
                  hint: option.mode == mode
                      ? l.a11ySelected
                      : l.a11yNotSelected,
                  onTap: () =>
                      ref.read(themeModeProvider.notifier).set(option.mode),
                  child: ExcludeSemantics(
                    child: InkWell(
                      onTap: () =>
                          ref.read(themeModeProvider.notifier).set(option.mode),
                      borderRadius: AppRadius.rSm,
                      child: Container(
                        constraints: const BoxConstraints(
                          minHeight: AppSpace.minTapTarget,
                        ),
                        padding: const EdgeInsets.symmetric(
                          vertical: AppSpace.md,
                        ),
                        child: Row(
                          children: [
                            Icon(
                              option.icon,
                              size: AppIconSize.large,
                              color: c.textPrimary,
                            ),
                            const SizedBox(width: AppSpace.lg),
                            Expanded(
                              child: Text(
                                option.label,
                                style: Theme.of(context).textTheme.titleSmall,
                              ),
                            ),
                            if (option.mode == mode)
                              Icon(
                                Icons.check_rounded,
                                size: AppIconSize.medium,
                                color: c.brandInk,
                              )
                            else
                              const SizedBox(width: AppIconSize.medium),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }
}
