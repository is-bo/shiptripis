/// Shared heading for account screens.
library;

import 'package:flutter/material.dart';

import '../../design/identity.dart';
import '../../design/tokens.dart';

class AuthHeader extends StatelessWidget {
  const AuthHeader({
    required this.headline,
    required this.subhead,
    this.showBack = true,
    super.key,
  });

  final String headline;

  final String subhead;
  final bool showBack;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final text = Theme.of(context).textTheme;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (showBack)
          // The arrow's own padding would push it off the text's edge.
          Transform.translate(
            offset: Offset(context.isRtl ? AppSpace.md : -AppSpace.md, 0),
            child: const PageBackButton(),
          )
        else
          const ShipTripMark(),
        const SizedBox(height: AppSpace.lg),
        Semantics(
          header: true,
          child: Text(headline, style: text.headlineLarge),
        ),
        const SizedBox(height: AppSpace.sm),
        Text(subhead, style: text.bodyLarge?.copyWith(color: c.textSecondary)),
        const SizedBox(height: AppSpace.xxl),
      ],
    );
  }
}
