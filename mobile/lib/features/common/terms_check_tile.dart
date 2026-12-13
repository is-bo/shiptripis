/// The one Terms box: "I am 18 or older and I accept the Terms of Service and
/// the Privacy Policy", with both names as links to the public pages.
///
/// Used by sign-up, the Terms screen and guest checkout, so the claim, the
/// links and the target stay the same on every surface. The caller owns the
/// value, the validation message and whether the box is required.
library;

import 'package:flutter/material.dart';

import '../../design/tokens.dart';
import '../../l10n/app_localizations.dart';
import 'legal_links.dart';

class TermsCheckTile extends StatelessWidget {
  const TermsCheckTile({
    required this.value,
    required this.onChanged,
    this.errorText,
    super.key,
  });

  final bool value;
  final ValueChanged<bool> onChanged;

  /// Shown under the statement, in the danger colour and announced when it
  /// appears.
  final String? errorText;

  @override
  Widget build(BuildContext context) {
    final l = L.of(context);
    final c = context.colors;
    final text = Theme.of(context).textTheme;
    final linkStyle = text.bodyMedium?.copyWith(
      color: c.brandInk,
      decoration: TextDecoration.underline,
      decorationColor: c.brandInk,
    );
    final statement = [
      l.authTermsAcceptPrefix,
      l.profileTerms,
      l.authTermsAcceptAnd,
      l.profilePrivacy,
      l.authTermsAcceptEnd,
    ].join();

    Widget link(String label, String path) => Semantics(
      button: true,
      child: InkWell(
        onTap: () => openLegalUrl(context, path),
        borderRadius: AppRadius.rSm,
        child: ConstrainedBox(
          constraints: const BoxConstraints(
            minHeight: AppSpace.minTapTarget,
            minWidth: AppSpace.minTapTarget,
          ),
          child: Align(
            widthFactor: 1,
            heightFactor: 1,
            child: Text(label, style: linkStyle),
          ),
        ),
      ),
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Semantics(
              label: statement,
              child: Checkbox(
                value: value,
                onChanged: (next) => onChanged(next ?? false),
              ),
            ),
            const SizedBox(width: AppSpace.sm),
            Expanded(
              child: Padding(
                // The box is 48 tall; this centres the first line with it.
                padding: const EdgeInsets.only(top: AppSpace.md),
                child: Wrap(
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(l.authTermsAcceptPrefix, style: text.bodyMedium),
                    link(l.profileTerms, '/terms'),
                    Text(l.authTermsAcceptAnd, style: text.bodyMedium),
                    link(l.profilePrivacy, '/privacy'),
                    Text(l.authTermsAcceptEnd, style: text.bodyMedium),
                  ],
                ),
              ),
            ),
          ],
        ),
        if (errorText != null)
          Padding(
            padding: const EdgeInsetsDirectional.only(
              start: AppSpace.minTapTarget,
              top: AppSpace.xs,
            ),
            child: Semantics(
              liveRegion: true,
              child: Text(
                errorText!,
                style: text.bodySmall?.copyWith(color: c.danger),
              ),
            ),
          ),
      ],
    );
  }
}
