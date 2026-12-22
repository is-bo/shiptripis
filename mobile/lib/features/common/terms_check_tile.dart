/// The one Terms box: "I am 18 or older and I accept the Terms of Service and
/// the Privacy Policy", with both names as links to the public pages.
///
/// Used by sign-up, the Terms screen and guest checkout, so the claim, the
/// links and the target stay the same on every surface. The caller owns the
/// value, the validation message and whether the box is required.
library;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';

import '../../design/tokens.dart';
import '../../l10n/app_localizations.dart';
import 'legal_links.dart';

class TermsCheckTile extends StatefulWidget {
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
  State<TermsCheckTile> createState() => _TermsCheckTileState();
}

class _TermsCheckTileState extends State<TermsCheckTile> {
  late final _terms = TapGestureRecognizer()
    ..onTap = () => openLegalUrl(context, '/terms');
  late final _privacy = TapGestureRecognizer()
    ..onTap = () => openLegalUrl(context, '/privacy');

  @override
  void dispose() {
    _terms.dispose();
    _privacy.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l = L.of(context);
    final c = context.colors;
    final text = Theme.of(context).textTheme;
    final link = TextStyle(
      color: c.info,
      decoration: TextDecoration.underline,
      decorationColor: c.info,
    );
    final statement = TextSpan(
      style: text.bodyMedium,
      children: [
        TextSpan(text: l.authTermsAcceptPrefix),
        TextSpan(text: l.profileTerms, style: link, recognizer: _terms),
        TextSpan(text: l.authTermsAcceptAnd),
        TextSpan(text: l.profilePrivacy, style: link, recognizer: _privacy),
        TextSpan(text: l.authTermsAcceptEnd),
      ],
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // The box is 18 wide in a target of 48: pulled to the page's edge.
            Transform.translate(
              offset: Offset(context.isRtl ? AppSpace.md : -AppSpace.md, 0),
              child: Semantics(
                label: statement.toPlainText(),
                child: Checkbox(
                  value: widget.value,
                  onChanged: (next) => widget.onChanged(next ?? false),
                ),
              ),
            ),
            Expanded(
              child: Padding(
                // The box is 48 tall; this centres the first line with it.
                padding: const EdgeInsets.only(top: AppSpace.md),
                child: Text.rich(statement),
              ),
            ),
          ],
        ),
        if (widget.errorText case final error?)
          Padding(
            padding: const EdgeInsetsDirectional.only(
              start: AppSpace.minTapTarget,
              top: AppSpace.xs,
            ),
            child: Semantics(
              liveRegion: true,
              child: Text(
                error,
                style: text.bodySmall?.copyWith(color: c.danger),
              ),
            ),
          ),
      ],
    );
  }
}
