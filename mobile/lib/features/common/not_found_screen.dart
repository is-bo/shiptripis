/// Shown when a deep link points somewhere that no longer exists.
library;

import 'package:flutter/material.dart';

import '../../app/router.dart';
import '../../design/components/navigation.dart';
import '../../design/components/primitives.dart';
import '../../design/layout/app_scaffold.dart';
import '../../design/tokens.dart';
import '../../l10n/app_localizations.dart';

class RouteNotFoundScreen extends StatelessWidget {
  const RouteNotFoundScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final l = L.of(context);
    final c = context.colors;
    final text = Theme.of(context).textTheme;
    return AppScaffold(
      topBar: AppTopBar(
        title: l.notFoundTitle,
        showTitle: false,
        showBack: Navigator.of(context).canPop(),
      ),
      body: Center(
        child: SingleChildScrollView(
          padding: AppScrollPadding.pageWithFooter(context),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ExcludeSemantics(
                child: Icon(
                  Icons.travel_explore_rounded,
                  size: 48,
                  color: c.textPrimary,
                ),
              ),
              const SizedBox(height: AppSpace.lg),
              Semantics(
                header: true,
                child: Text(
                  l.notFoundTitle,
                  style: text.headlineLarge,
                  textAlign: TextAlign.center,
                ),
              ),
              const SizedBox(height: AppSpace.xs),
              Text(
                l.notFoundBody,
                style: text.bodyLarge?.copyWith(color: c.textSecondary),
                textAlign: TextAlign.center,
              ),
            ],
          ),
        ),
      ),
      footer: AppButton(
        label: l.notFoundGoHome,
        onPressed: () => context.goHome(),
      ),
    );
  }
}
