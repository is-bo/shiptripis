/// Shared heading for account screens.
library;

import 'package:flutter/material.dart';

import '../../design/identity.dart';
import '../../design/tokens.dart';

class AuthHeader extends StatelessWidget {
  const AuthHeader({
    required this.headline,
    this.subhead,
    this.title,
    this.showBack = true,
    this.showMark = false,
    this.closes = false,
    this.onClose,
    super.key,
  });

  final String headline;
  final String? subhead;

  /// What the page is, beside the arrow.
  final String? title;
  final bool showBack;

  /// The Wassla mark, for a page that greets.
  final bool showMark;

  /// A cross instead of the arrow, for a step that closes. [onClose] says how
  /// when it is not a plain pop.
  final bool closes;
  final VoidCallback? onClose;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final text = Theme.of(context).textTheme;
    // Nothing to go back to: a page opened by a link or by the router itself.
    final back = showBack && !closes && Navigator.of(context).canPop();
    final button = closes
        ? PageCloseButton(onPressed: onClose)
        : back
        ? const PageBackButton()
        : null;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // The button's own padding would push it off the text's edge.
        if (button != null || showMark || title != null)
          Transform.translate(
            offset: Offset(
              button == null
                  ? 0
                  : context.isRtl
                  ? AppSpace.md
                  : -AppSpace.md,
              0,
            ),
            child: ConstrainedBox(
              constraints: const BoxConstraints(
                minHeight: AppSpace.minTapTarget,
              ),
              child: Row(
                children: [
                  ?button,
                  if (showMark) const ShipTripMark(),
                  if (title != null)
                    Expanded(child: Text(title!, style: text.titleSmall)),
                ],
              ),
            ),
          ),
        SizedBox(height: showMark ? AppSpace.x3l : AppSpace.sm),
        Semantics(
          header: true,
          child: Text(headline, style: text.headlineLarge),
        ),
        if (subhead != null) ...[
          const SizedBox(height: AppSpace.xs),
          Text(
            subhead!,
            style: text.bodyLarge?.copyWith(color: c.textSecondary),
          ),
        ],
        const SizedBox(height: AppSpace.xxl),
      ],
    );
  }
}
