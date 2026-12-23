/// Reusable composer with camera button, safety note, and offline banner.
library;

import 'package:flutter/material.dart';

import '../../design/tokens.dart';
import '../../l10n/app_localizations.dart';

class ChatComposer extends StatelessWidget {
  const ChatComposer({
    required this.controller,
    required this.onSend,
    this.onPickPhoto,
    this.showOfflineBanner = false,
    this.safetyNote,
    this.topSlot,
    super.key,
  });

  final TextEditingController controller;
  final VoidCallback onSend;
  final VoidCallback? onPickPhoto;

  /// Shown only while at least one message waits because the connection failed.
  final bool showOfflineBanner;

  /// Safety line above the composer; defaults to [L.chatNeverShareCodes].
  final String? safetyNote;

  /// Optional strip rendered between the safety note and the input row (e.g.
  /// an attached delivery card or button in support chat).
  final Widget? topSlot;

  @override
  Widget build(BuildContext context) {
    final l = L.of(context);
    final c = context.colors;
    OutlineInputBorder shape(Color color) => OutlineInputBorder(
      borderRadius: AppRadius.rXl,
      borderSide: BorderSide(color: color),
    );

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (showOfflineBanner) ...[
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(
              horizontal: AppSpace.md,
              vertical: AppSpace.sm,
            ),
            decoration: BoxDecoration(
              color: c.attentionSoft,
              borderRadius: AppRadius.rMd,
            ),
            child: Row(
              children: [
                Icon(
                  Icons.wifi_off_rounded,
                  size: AppIconSize.medium,
                  color: c.attention,
                ),
                const SizedBox(width: AppSpace.sm),
                Expanded(
                  child: Text(
                    l.chatOfflineBanner,
                    style: Theme.of(
                      context,
                    ).textTheme.bodySmall?.copyWith(color: c.textPrimary),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: AppSpace.sm),
        ],
        // A handover code read out in chat defeats the whole point of it, and
        // chat is exactly where somebody would think to put one.
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(
              Icons.shield_outlined,
              size: AppIconSize.medium,
              color: c.attention,
            ),
            const SizedBox(width: AppSpace.sm),
            Flexible(
              child: Text(
                safetyNote ?? l.chatNeverShareCodes,
                style: Theme.of(
                  context,
                ).textTheme.bodySmall?.copyWith(color: c.attention),
              ),
            ),
          ],
        ),
        if (topSlot != null) ...[const SizedBox(height: AppSpace.sm), topSlot!],
        const SizedBox(height: AppSpace.md),
        Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            if (onPickPhoto != null) ...[
              IconButton(
                onPressed: onPickPhoto,
                tooltip: l.chatAddPhoto,
                style: IconButton.styleFrom(
                  fixedSize: const Size.square(48),
                  foregroundColor: c.textPrimary,
                ),
                icon: const Icon(Icons.photo_camera_outlined),
              ),
              const SizedBox(width: AppSpace.xs),
            ],
            Expanded(
              child: TextField(
                controller: controller,
                maxLines: 5,
                minLines: 1,
                maxLength: 2000,
                textCapitalization: TextCapitalization.sentences,
                textInputAction: TextInputAction.newline,
                decoration: InputDecoration(
                  hintText: l.chatComposerHint,
                  counterText: '',
                  helperText: null,
                  border: shape(c.hairlineStrong),
                  enabledBorder: shape(c.hairlineStrong),
                  focusedBorder: shape(c.focus),
                ),
              ),
            ),
            const SizedBox(width: AppSpace.sm),
            IconButton.filled(
              onPressed: onSend,
              tooltip: l.chatSend,
              style: IconButton.styleFrom(
                fixedSize: const Size.square(52),
                backgroundColor: Theme.of(context).colorScheme.primary,
                foregroundColor: Theme.of(context).colorScheme.onPrimary,
              ),
              icon: const Icon(Icons.send_rounded),
            ),
          ],
        ),
      ],
    );
  }
}
