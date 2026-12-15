/// Shared heading for account screens.
library;

import 'package:flutter/material.dart';

import '../../design/identity.dart';
import '../../design/tokens.dart';

class AuthHeader extends StatelessWidget {
  const AuthHeader({
    required this.stamp,
    required this.headline,
    required this.subhead,
    this.stampColor,
    this.showBack = true,
    super.key,
  });

  /// The passport stamp — "WELCOME BACK", "JOIN THE CORRIDOR".
  final String stamp;

  /// Two or three short lines. Explicit `\n` in the catalogue, because where
  /// this breaks is a typographic decision and each language breaks it
  /// somewhere different.
  final String headline;

  final String subhead;
  final Color? stampColor;
  final bool showBack;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final text = Theme.of(context).textTheme;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (showBack) ...[
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: PaperBackButton(),
          ),
          const SizedBox(height: AppSpace.xxl),
        ],
        Entrance(
          rise: -6,
          child: StampChip(label: stamp, color: stampColor ?? c.danger),
        ),
        const SizedBox(height: AppSpace.lg),
        Entrance(
          delay: const Duration(milliseconds: 60),
          rise: 8,
          child: Text(headline, style: text.headlineLarge),
        ),
        const SizedBox(height: AppSpace.md),
        Entrance(
          delay: const Duration(milliseconds: 140),
          rise: 6,
          child: Text(
            subhead,
            style: text.bodyMedium?.copyWith(color: c.textSecondary),
          ),
        ),
        const SizedBox(height: AppSpace.x3l),
      ],
    );
  }
}
