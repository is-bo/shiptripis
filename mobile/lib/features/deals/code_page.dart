/// The navy page a secret code is shown on.
///
/// Dark so that the tiles are the only thing on it: it is held up across a
/// doorstep. The same page turns green when the other person's phone has
/// accepted the code. It never fetches a code and never keeps one: the screen
/// that owns the code passes it in and drops it.
library;

import 'package:flutter/material.dart';

import '../../design/components/codes.dart';
import '../../design/components/navigation.dart';
import '../../design/components/primitives.dart';
import '../../design/components/status.dart';
import '../../design/identity.dart';
import '../../design/layout/app_scaffold.dart';
import '../../design/tokens.dart';
import '../../domain/deal.dart';
import '../../domain/delivery_request.dart' show ItemCategory;
import '../../domain/handover.dart';
import '../../l10n/app_localizations.dart';
import '../common/delivery_card.dart';
import '../problems/problem_widgets.dart';
import 'deal_parts.dart';

/// Handover codes are eight letters and digits (`3F7KQP9M`).
const handoverCodeLength = 8;

/// The ink of everything on the page that is not a tile.
final Color codePageInk = AppColorScheme.light.onBrand;

class CodePage extends StatelessWidget {
  const CodePage({
    required this.deal,
    required this.pageTitle,
    required this.title,
    required this.subtitle,
    required this.codeLabel,
    required this.footer,
    this.code,
    this.accepted = false,
    this.caption,
    this.notice,
    this.onCopy,
    super.key,
  });

  final Deal deal;

  /// What a screen reader calls the page.
  final String pageTitle;
  final String title;
  final String subtitle;
  final String codeLabel;

  /// Null draws empty tiles.
  final RevealedCode? code;

  /// The code went through: the tick, and green tiles.
  final bool accepted;
  final String? caption;
  final Widget? notice;
  final VoidCallback? onCopy;
  final List<Widget> footer;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final code = this.code;
    // The code comes first: on a short page the picture makes room for it, and
    // the small print follows it instead of standing in front of it.
    final short = isShortPage(context);
    final below = short && code != null && !accepted;
    // Before it is shown, a short page keeps only the button in reach.
    final held = short && code == null && !accepted ? 1 : footer.length;
    Widget column(Iterable<Widget> children) =>
        Column(mainAxisSize: MainAxisSize.min, children: [...children]);
    return AppScaffold(
      background: AppColorScheme.light.brand,
      topBar: AppTopBar(
        title: pageTitle,
        showBack: true,
        showTitle: false,
        foreground: codePageInk,
        actions: [
          if (!accepted) DeliveryHelpLink(deal: deal, tone: codePageInk),
        ],
      ),
      footer: below ? null : column(footer.take(held)),
      body: ListView(
        padding: AppScrollPadding.pageWithFooter(context, top: AppSpace.sm),
        children: [
          if (accepted || !short) ...[
            Center(
              child: accepted
                  ? const DoneMark(onDark: true)
                  : Container(
                      padding: const EdgeInsets.all(3),
                      decoration: BoxDecoration(
                        color: codePageInk,
                        borderRadius: AppRadius.rMd,
                      ),
                      child: ParcelThumb(
                        requestId: deal.deliveryRequestId,
                        category: deal.parcel?.category ?? ItemCategory.unknown,
                        size: 96,
                      ),
                    ),
            ),
            const SizedBox(height: AppSpace.xxl),
          ],
          Semantics(
            header: true,
            liveRegion: accepted,
            child: Text(
              title,
              textAlign: TextAlign.center,
              style: text.headlineLarge?.copyWith(color: codePageInk),
            ),
          ),
          const SizedBox(height: AppSpace.sm),
          Text(
            subtitle,
            textAlign: TextAlign.center,
            style: text.bodyLarge?.copyWith(color: codePageInk),
          ),
          if (notice != null) ...[const SizedBox(height: AppSpace.lg), notice!],
          const SizedBox(height: AppSpace.xxl),
          if (code != null)
            CodeDisplay(
              // `code` is the plaintext a screen reader spells out;
              // `formatted` is the server's own grouping.
              code: code.code,
              formatted: code.formatted,
              label: codeLabel,
              accepted: accepted,
              onDark: true,
              onCopy: onCopy,
            )
          else if (!accepted)
            const ExcludeSemantics(
              child: Opacity(
                opacity: 0.35,
                child: CodeTiles(length: handoverCodeLength, onDark: true),
              ),
            ),
          if (caption != null) ...[
            const SizedBox(height: AppSpace.xxl),
            Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 270),
                child: Text(
                  caption!,
                  textAlign: TextAlign.center,
                  style: text.titleSmall?.copyWith(color: codePageInk),
                ),
              ),
            ),
          ],
          if (below || held < footer.length) ...[
            const SizedBox(height: AppSpace.lg),
            column(below ? footer : footer.skip(held)),
          ],
        ],
      ),
    );
  }
}

/// The one line that must be read under a shown code, and the way to replace
/// the code.
class CodePageWarning extends StatelessWidget {
  const CodePageWarning({
    required this.message,
    required this.onRotate,
    super.key,
  });

  final String message;
  final VoidCallback? onRotate;

  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    children: [
      Row(
        mainAxisAlignment: MainAxisAlignment.center,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(
            Icons.lock_outline_rounded,
            size: AppIconSize.medium,
            color: codePageInk,
          ),
          const SizedBox(width: AppSpace.sm),
          Flexible(
            child: Text(
              message,
              style: Theme.of(
                context,
              ).textTheme.bodyMedium?.copyWith(color: codePageInk),
            ),
          ),
        ],
      ),
      QuietLink(
        label: L.of(context).codeRotate,
        color: codePageInk,
        onPressed: onRotate,
      ),
    ],
  );
}

/// Confirms a typed code. Until it is whole, the button says how many
/// characters are missing instead of failing.
class CodeSubmitButton extends StatelessWidget {
  const CodeSubmitButton({
    required this.controller,
    required this.label,
    required this.isLoading,
    required this.onPressed,
    super.key,
  });

  final TextEditingController controller;
  final String label;
  final bool isLoading;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
    valueListenable: controller,
    builder: (context, value, _) {
      final missing = handoverCodeLength - value.text.length;
      return AppButton(
        label: missing > 0 ? L.of(context).codeMoreToType(missing) : label,
        isLoading: isLoading,
        onPressed: missing > 0 ? null : onPressed,
      );
    },
  );
}

/// Too many wrong tries: until when, on the server's clock, and what to do.
class CodeLockout extends StatelessWidget {
  const CodeLockout({
    required this.until,
    required this.message,
    required this.onElapsed,
    super.key,
  });

  final DateTime until;
  final String message;

  /// The end of the wait only opens the field again. Whether the code works
  /// stays the server's answer.
  final VoidCallback onElapsed;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      InfoNotice(
        title: L.of(context).codeLockedTitle,
        message: message,
        tone: StatusTone.bad,
        icon: Icons.lock_clock_outlined,
      ),
      const SizedBox(height: AppSpace.sm),
      CodeCountdown(target: until, onElapsed: onElapsed),
    ],
  );
}
