/// A parcel's tracking number.
///
/// One widget for every screen that refers to a parcel (plan 1.5 rule 12), so
/// the number looks, reads and copies the same everywhere. It identifies a
/// parcel and authorises nothing: no screen, link or search opens anything from
/// a typed number.
///
/// Three properties are structural rather than left to each screen:
///
/// * **Left to right, always.** `WSL-7K3M9QXD` is a machine token. In Arabic
///   text it is isolated and laid out left to right so it is read, spoken and
///   copied in the order it was issued.
/// * **Spelled out for a screen reader.** "W S L 7 K 3 M 9 Q X D", never "seven
///   K three M nine".
/// * **Absent means nothing.** A payload without a number (an older cached one,
///   or a viewer the server does not show it to) renders no row at all, not a
///   placeholder.
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';

import '../../l10n/app_localizations.dart';
import '../tokens.dart';
import '../typography.dart';
import 'primitives.dart';

class TrackingNumberView extends StatefulWidget {
  const TrackingNumberView({
    required this.number,
    this.dense = false,
    super.key,
  });

  /// The server's number, or null/empty to render nothing.
  final String? number;

  /// A single quiet line for lists and cards that open a detail screen: the
  /// label and the number, with no copy button. The detail screen offers it.
  final bool dense;

  @override
  State<TrackingNumberView> createState() => _TrackingNumberViewState();
}

class _TrackingNumberViewState extends State<TrackingNumberView>
    with _CopiesInPlace {
  @override
  Widget build(BuildContext context) {
    final number = widget.number?.trim();
    if (number == null || number.isEmpty) return const SizedBox.shrink();

    final l = L.of(context);
    final c = context.colors;
    final text = Theme.of(context).textTheme;
    final spoken = _spelledOut(number);

    final figure = Directionality(
      textDirection: TextDirection.ltr,
      child: FittedBox(
        fit: BoxFit.scaleDown,
        alignment: AlignmentDirectional.centerStart,
        child: Text(
          number,
          maxLines: 1,
          style: AppTypography.code(
            color: c.textPrimary,
            size: widget.dense ? AppTypography.secondary : AppTypography.body,
            weight: 500,
          ).copyWith(letterSpacing: widget.dense ? 0.6 : 1.2),
        ),
      ),
    );

    if (widget.dense) {
      return Semantics(
        label: '${l.trackingNumberLabel}, $spoken',
        excludeSemantics: true,
        // A Wrap, not a Row: on a narrow card the number moves under its
        // label instead of being cut.
        child: Wrap(
          spacing: AppSpace.sm,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text(
              l.trackingNumberLabel,
              style: text.bodySmall?.copyWith(color: c.textTertiary),
            ),
            figure,
          ],
        ),
      );
    }

    return AppInsetGroup(
      padding: const EdgeInsetsDirectional.only(
        start: AppSpace.lg,
        end: AppSpace.sm,
        top: AppSpace.sm,
        bottom: AppSpace.sm,
      ),
      child: Row(
        children: [
          Expanded(
            child: Semantics(
              label: '${l.trackingNumberLabel}, $spoken',
              excludeSemantics: true,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    l.trackingNumberLabel,
                    style: text.labelMedium?.copyWith(color: c.textSecondary),
                  ),
                  const SizedBox(height: AppSpace.xs),
                  // Start-aligned in both directions, so the label and the
                  // number share one edge in Arabic.
                  Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: figure,
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(width: AppSpace.md),
          Semantics(
            button: true,
            label: _copied ? l.actionCopied : l.trackingNumberCopy,
            onTap: () => _copy(number, l.trackingNumberCopied),
            child: ExcludeSemantics(
              child: IconButton(
                onPressed: () => _copy(number, l.trackingNumberCopied),
                tooltip: l.trackingNumberCopy,
                icon: Icon(
                  _copied ? Icons.check_rounded : Icons.copy_rounded,
                  size: AppIconSize.medium,
                  color: _copied ? c.success : c.textSecondary,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// "W S L 7 K 3 M 9 Q X D".
String _spelledOut(String number) =>
    number.replaceAll('-', '').split('').join(' ');

/// Copies a value, says so to a screen reader, and shows it for two seconds.
mixin _CopiesInPlace<T extends StatefulWidget> on State<T> {
  bool _copied = false;
  Timer? _reset;

  @override
  void dispose() {
    _reset?.cancel();
    super.dispose();
  }

  Future<void> _copy(String value, String announcement) async {
    final view = View.maybeOf(context);
    final direction = Directionality.of(context);
    await Clipboard.setData(ClipboardData(text: value));
    if (!mounted) return;
    HapticFeedback.selectionClick();
    setState(() => _copied = true);
    if (view != null) {
      unawaited(
        SemanticsService.sendAnnouncement(view, announcement, direction),
      );
    }
    _reset?.cancel();
    _reset = Timer(const Duration(seconds: 2), () {
      if (mounted) setState(() => _copied = false);
    });
  }
}

/// A number to quote, as a row of an [AppRowCard]: left to right in every
/// language, with a copy button that confirms in place.
class CopyRow extends StatefulWidget {
  const CopyRow({
    required this.icon,
    required this.value,
    required String this.caption,
    super.key,
  });

  /// The parcel's tracking number, spelled out for a screen reader.
  const CopyRow.trackingNumber(
    this.value, {
    this.icon = Icons.tag_rounded,
    super.key,
  }) : caption = null;

  final IconData icon;
  final String value;

  /// Null for a tracking number, which has its own words.
  final String? caption;

  @override
  State<CopyRow> createState() => _CopyRowState();
}

class _CopyRowState extends State<CopyRow> with _CopiesInPlace {
  @override
  Widget build(BuildContext context) {
    final l = L.of(context);
    final c = context.colors;
    final text = Theme.of(context).textTheme;
    final value = widget.value;
    final isTracking = widget.caption == null;
    final caption = widget.caption ?? l.trackingNumberLabel;

    return ConstrainedBox(
      constraints: const BoxConstraints(
        minHeight: AppSpace.minTapTarget + AppSpace.sm,
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: AppSpace.sm),
        child: Row(
          children: [
            ConstrainedBox(
              constraints: const BoxConstraints(minWidth: 40),
              child: Center(
                widthFactor: 1,
                child: Icon(
                  widget.icon,
                  size: AppIconSize.large,
                  color: c.textPrimary,
                ),
              ),
            ),
            const SizedBox(width: AppSpace.md),
            Expanded(
              child: Semantics(
                label: '$caption, ${isTracking ? _spelledOut(value) : value}',
                excludeSemantics: true,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Directionality(
                      textDirection: TextDirection.ltr,
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(
                          value,
                          maxLines: 1,
                          style: isTracking
                              ? AppTypography.code(
                                  color: c.textPrimary,
                                  size: AppTypography.body,
                                  weight: 600,
                                ).copyWith(letterSpacing: 0.8)
                              : text.titleSmall,
                        ),
                      ),
                    ),
                    Text(
                      caption,
                      style: text.bodyMedium?.copyWith(color: c.textSecondary),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(width: AppSpace.sm),
            AppIconButton(
              icon: _copied ? Icons.check_rounded : Icons.copy_rounded,
              label: _copied
                  ? l.actionCopied
                  : (isTracking ? l.trackingNumberCopy : l.actionCopy),
              tone: _copied ? c.success : c.textSecondary,
              onPressed: () => _copy(
                value,
                isTracking ? l.trackingNumberCopied : l.actionCopied,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
