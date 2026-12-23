/// Reusable message bubbles for any chat conversation.
library;

import 'dart:io';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart' show Bidi;

import '../../core/api/api_exception.dart';
import '../../core/api/error_codes.dart';
import '../../core/format/locale_formats.dart';
import '../../core/media/avatar_cache.dart';
import '../../design/tokens.dart';
import '../../domain/chat.dart';
import '../../l10n/app_localizations.dart';
import 'chat_photo.dart';

const double _maxPhotoHeight = 280;
const double _minPhotoHeight = 110;

Size _photoBoxSize(int width, int height, double maxWidth) {
  final ratio = (width > 0 && height > 0) ? width / height : 4 / 3;
  var boxWidth = maxWidth;
  var boxHeight = boxWidth / ratio;
  if (boxHeight > _maxPhotoHeight) {
    boxHeight = _maxPhotoHeight;
    boxWidth = (boxHeight * ratio).clamp(120, maxWidth);
  } else if (boxHeight < _minPhotoHeight) {
    boxHeight = _minPhotoHeight;
  }
  return Size(boxWidth, boxHeight);
}

class ChatBubble extends StatelessWidget {
  const ChatBubble({
    required this.message,
    required this.isMine,
    required this.conversationKey,
    this.senderName = '',
    this.onReport,
    this.onRefreshPhoto,
    super.key,
  });

  final ChatMessage message;
  final bool isMine;
  final String conversationKey;
  final String senderName;

  /// Pressing and holding a received message reports it. Null for the
  /// viewer's own messages and for removed ones.
  final VoidCallback? onReport;

  /// Re-reads this message once when a signed photo link expires.
  final Future<void> Function()? onRefreshPhoto;

  @override
  Widget build(BuildContext context) {
    final l = L.of(context);
    final c = context.colors;
    final text = Theme.of(context).textTheme;
    final locale = Localizations.localeOf(context);
    final when = message.createdAt;
    final timeLabel = when == null ? null : LocaleFormats.time(locale, when);
    final removed = message.removed;
    final hasPhoto =
        !removed && (message.photo != null || message.photoExpired);
    final maxBubbleWidth = MediaQuery.sizeOf(context).width * 0.76;
    final ink = removed
        ? c.textTertiary
        : isMine
        ? c.onBrand
        : c.textPrimary;

    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpace.md),
      child: Align(
        alignment: isMine
            ? AlignmentDirectional.centerEnd
            : AlignmentDirectional.centerStart,
        child: ConstrainedBox(
          constraints: BoxConstraints(maxWidth: maxBubbleWidth),
          child: ChatReportable(
            onReport: onReport,
            child: Container(
              padding: hasPhoto
                  ? const EdgeInsets.all(AppSpace.xs)
                  : const EdgeInsets.symmetric(
                      horizontal: AppSpace.lg,
                      vertical: AppSpace.md,
                    ),
              decoration: BoxDecoration(
                color: removed
                    ? c.surfaceSunken
                    : isMine
                    ? c.brand
                    : c.surface,
                borderRadius: BorderRadiusDirectional.only(
                  topStart: const Radius.circular(AppRadius.lg),
                  topEnd: const Radius.circular(AppRadius.lg),
                  bottomStart: Radius.circular(
                    isMine ? AppRadius.lg : AppRadius.xs,
                  ),
                  bottomEnd: Radius.circular(
                    isMine ? AppRadius.xs : AppRadius.lg,
                  ),
                ),
                border: isMine && !removed
                    ? null
                    : Border.all(color: c.hairline),
              ),
              child: IntrinsicWidth(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (removed)
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            Icons.block_rounded,
                            size: AppIconSize.small,
                            color: ink,
                          ),
                          const SizedBox(width: AppSpace.xs),
                          Flexible(
                            child: Text(
                              l.chatMessageRemoved,
                              style: text.bodyLarge?.copyWith(
                                color: ink,
                                fontStyle: FontStyle.italic,
                              ),
                            ),
                          ),
                        ],
                      )
                    else ...[
                      if (message.photoExpired)
                        _ExpiredPhotoBox(
                          maxWidth: maxBubbleWidth - AppSpace.xs * 2,
                          isMine: isMine,
                        )
                      else if (message.photo case final photo?)
                        _NetworkPhotoBox(
                          photo: photo,
                          cacheKey: chatPhotoCacheKey(
                            conversationKey: conversationKey,
                            messageId: message.id,
                            url: photo.url,
                          ),
                          maxWidth: maxBubbleWidth - AppSpace.xs * 2,
                          semanticLabel: isMine
                              ? (timeLabel == null
                                    ? l.chatPhotoMineNoTime
                                    : l.chatPhotoMine(timeLabel))
                              : (timeLabel == null
                                    ? l.chatPhotoFromNoTime(senderName)
                                    : l.chatPhotoFrom(senderName, timeLabel)),
                          caption: message.body,
                          onRefresh: onRefreshPhoto,
                        ),
                      if (message.body.isNotEmpty)
                        Padding(
                          padding: hasPhoto
                              ? const EdgeInsets.fromLTRB(
                                  AppSpace.sm,
                                  AppSpace.sm,
                                  AppSpace.sm,
                                  AppSpace.xs,
                                )
                              : EdgeInsets.zero,
                          child: Text(
                            message.body,
                            // Each message reads in its own direction, whatever the app's.
                            textDirection:
                                Bidi.detectRtlDirectionality(message.body)
                                ? TextDirection.rtl
                                : TextDirection.ltr,
                            style: text.bodyLarge?.copyWith(color: ink),
                          ),
                        ),
                    ],
                    if (timeLabel != null)
                      Padding(
                        padding: hasPhoto
                            ? const EdgeInsetsDirectional.only(
                                start: AppSpace.sm,
                                end: AppSpace.sm,
                                bottom: AppSpace.xs,
                              )
                            : EdgeInsets.zero,
                        child: Align(
                          alignment: AlignmentDirectional.centerEnd,
                          child: Text(
                            timeLabel,
                            style: text.labelSmall?.copyWith(
                              color: isMine && !removed
                                  ? c.onBrand.withValues(alpha: 0.8)
                                  : c.textTertiary,
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _ExpiredPhotoBox extends StatelessWidget {
  const _ExpiredPhotoBox({required this.maxWidth, required this.isMine});

  final double maxWidth;
  final bool isMine;

  @override
  Widget build(BuildContext context) {
    final l = L.of(context);
    final c = context.colors;
    final ink = isMine ? c.onBrand.withValues(alpha: 0.85) : c.textSecondary;
    return Container(
      width: maxWidth.clamp(180, maxWidth),
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpace.md,
        vertical: AppSpace.lg,
      ),
      decoration: BoxDecoration(
        color: isMine ? Colors.white.withValues(alpha: 0.1) : c.surfaceSunken,
        borderRadius: AppRadius.rMd,
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.hide_image_outlined, size: AppIconSize.medium, color: ink),
          const SizedBox(width: AppSpace.sm),
          Flexible(
            child: Text(
              l.chatPhotoExpired,
              style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                color: ink,
                fontStyle: FontStyle.italic,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _NetworkPhotoBox extends StatefulWidget {
  const _NetworkPhotoBox({
    required this.photo,
    required this.cacheKey,
    required this.maxWidth,
    required this.semanticLabel,
    required this.caption,
    this.onRefresh,
  });

  final ChatPhoto photo;
  final String cacheKey;
  final double maxWidth;
  final String semanticLabel;
  final String caption;
  final Future<void> Function()? onRefresh;

  @override
  State<_NetworkPhotoBox> createState() => _NetworkPhotoBoxState();
}

class _NetworkPhotoBoxState extends State<_NetworkPhotoBox> {
  bool _autoRefreshed = false;
  bool _showTapToReload = false;
  int _attempt = 0;

  @override
  void didUpdateWidget(_NetworkPhotoBox oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.photo.url != widget.photo.url) {
      _showTapToReload = false;
    }
  }

  Future<void> _handleError() async {
    if (!_autoRefreshed && widget.onRefresh != null) {
      _autoRefreshed = true;
      await widget.onRefresh!();
      if (!mounted) return;
      _evict();
      setState(() => _attempt++);
      return;
    }
    if (mounted && !_showTapToReload) {
      setState(() => _showTapToReload = true);
    }
  }

  void _evict() {
    PaintingBinding.instance.imageCache.evict(
      CachedNetworkImageProvider(widget.photo.url, cacheKey: widget.cacheKey),
    );
  }

  Future<void> _reloadManually() async {
    setState(() => _showTapToReload = false);
    if (widget.onRefresh != null) {
      await widget.onRefresh!();
    }
    if (!mounted) return;
    _evict();
    setState(() => _attempt++);
  }

  void _openViewer() {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        fullscreenDialog: true,
        builder: (_) => ChatPhotoViewer(
          photo: widget.photo,
          cacheKey: widget.cacheKey,
          caption: widget.caption,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l = L.of(context);
    final c = context.colors;
    final box = _photoBoxSize(
      widget.photo.width,
      widget.photo.height,
      widget.maxWidth,
    );

    if (_showTapToReload) {
      return Semantics(
        button: true,
        label: '${widget.semanticLabel}, ${l.chatPhotoTapToReload}',
        child: InkWell(
          onTap: _reloadManually,
          borderRadius: AppRadius.rMd,
          child: Container(
            width: box.width,
            height: box.height,
            decoration: BoxDecoration(
              color: c.surfaceSunken,
              borderRadius: AppRadius.rMd,
            ),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(
                  Icons.refresh_rounded,
                  size: AppIconSize.large,
                  color: c.textSecondary,
                ),
                const SizedBox(height: AppSpace.xs),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: AppSpace.sm),
                  child: Text(
                    l.chatPhotoTapToReload,
                    textAlign: TextAlign.center,
                    style: Theme.of(
                      context,
                    ).textTheme.bodySmall?.copyWith(color: c.textSecondary),
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }

    return Semantics(
      image: true,
      button: true,
      label: widget.semanticLabel,
      child: GestureDetector(
        onTap: _openViewer,
        child: ClipRRect(
          borderRadius: AppRadius.rMd,
          child: SizedBox(
            width: box.width,
            height: box.height,
            child: CachedNetworkImage(
              key: ValueKey('${widget.photo.url}#$_attempt'),
              imageUrl: widget.photo.url,
              cacheKey: widget.cacheKey,
              fit: BoxFit.cover,
              placeholder: (_, _) => ColoredBox(color: c.surfaceSunken),
              errorWidget: (_, _, _) {
                WidgetsBinding.instance.addPostFrameCallback((_) {
                  if (mounted) _handleError();
                });
                return ColoredBox(color: c.surfaceSunken);
              },
            ),
          ),
        ),
      ),
    );
  }
}

/// Makes a received message reportable by pressing and holding it, for touch
/// and for screen readers alike.
class ChatReportable extends StatelessWidget {
  const ChatReportable({
    required this.onReport,
    required this.child,
    super.key,
  });

  final VoidCallback? onReport;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    if (onReport == null) return child;
    return Semantics(
      onLongPressHint: L.of(context).chatReportTitle,
      child: GestureDetector(onLongPress: onReport, child: child),
    );
  }
}

class ChatPendingBubble extends StatelessWidget {
  const ChatPendingBubble({
    required this.message,
    required this.onRetry,
    this.onDelete,
    super.key,
  });

  final PendingChatMessage message;
  final VoidCallback? onRetry;
  final VoidCallback? onDelete;

  @override
  Widget build(BuildContext context) {
    final l = L.of(context);
    final c = context.colors;
    final text = Theme.of(context).textTheme;
    final maxBubbleWidth = MediaQuery.sizeOf(context).width * 0.76;
    final refused = message.state == PendingMessageState.refused;
    final errorCode = message.lastError is ApiException
        ? (message.lastError as ApiException).code
        : null;
    final errorLabel = switch (errorCode) {
      ApiErrorCode.chatPhotoInvalid ||
      ApiErrorCode.supportPhotoInvalid => l.chatPhotoInvalid,
      ApiErrorCode.supportMessageTooLong => l.supportMessageTooLong,
      ApiErrorCode.supportPhotoUnavailable => l.supportPhotoUnavailable,
      ApiErrorCode.supportDeliveryUnknown => l.supportDeliveryUnknown,
      ApiErrorCode.supportIdempotencyConflict => l.supportIdempotencyConflict,
      _ => l.chatMessageNotSent,
    };

    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpace.md),
      child: Align(
        alignment: AlignmentDirectional.centerEnd,
        child: ConstrainedBox(
          constraints: BoxConstraints(maxWidth: maxBubbleWidth),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Container(
                padding: message.hasPhoto
                    ? const EdgeInsets.all(AppSpace.xs)
                    : const EdgeInsets.symmetric(
                        horizontal: AppSpace.lg,
                        vertical: AppSpace.md,
                      ),
                decoration: BoxDecoration(
                  // Visibly not yet delivered: a lighter fill, so an unsent
                  // message never looks like a sent one.
                  color: refused ? c.dangerSoft : c.brandSoft,
                  borderRadius: const BorderRadius.all(
                    Radius.circular(AppRadius.lg),
                  ),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (message.photoPath case final path?) ...[
                      Builder(
                        builder: (context) {
                          final box = _photoBoxSize(
                            message.photoWidth ?? 0,
                            message.photoHeight ?? 0,
                            maxBubbleWidth - AppSpace.xs * 2,
                          );
                          return ClipRRect(
                            borderRadius: AppRadius.rMd,
                            child: SizedBox(
                              width: box.width,
                              height: box.height,
                              child: Image.file(
                                File(path),
                                fit: BoxFit.cover,
                                errorBuilder: (_, _, _) => ColoredBox(
                                  color: c.surfaceSunken,
                                  child: Icon(
                                    Icons.broken_image_outlined,
                                    color: c.textTertiary,
                                  ),
                                ),
                              ),
                            ),
                          );
                        },
                      ),
                    ],
                    if (message.body.isNotEmpty)
                      Padding(
                        padding: message.hasPhoto
                            ? const EdgeInsets.fromLTRB(
                                AppSpace.sm,
                                AppSpace.sm,
                                AppSpace.sm,
                                AppSpace.xs,
                              )
                            : EdgeInsets.zero,
                        child: Text(
                          message.body,
                          // Each message reads in its own direction, whatever the app's.
                          textDirection:
                              Bidi.detectRtlDirectionality(message.body)
                              ? TextDirection.rtl
                              : TextDirection.ltr,
                          style: text.bodyLarge?.copyWith(
                            color: refused ? c.onDangerSoft : c.textPrimary,
                          ),
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(height: AppSpace.xs),
              if (refused) ...[
                Text(
                  errorLabel,
                  style: text.labelSmall?.copyWith(color: c.danger),
                  textAlign: TextAlign.end,
                ),
                Wrap(
                  spacing: AppSpace.xs,
                  children: [
                    if (onRetry != null)
                      TextButton(
                        onPressed: onRetry,
                        style: TextButton.styleFrom(
                          minimumSize: const Size(48, 48),
                        ),
                        child: Text(l.chatTryAgain),
                      ),
                    if (onDelete != null)
                      TextButton(
                        onPressed: onDelete,
                        style: TextButton.styleFrom(
                          minimumSize: const Size(48, 48),
                          foregroundColor: c.danger,
                        ),
                        child: Text(l.chatDeletePending),
                      ),
                  ],
                ),
              ] else
                Text(
                  l.chatSending,
                  style: text.labelSmall?.copyWith(color: c.textTertiary),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
