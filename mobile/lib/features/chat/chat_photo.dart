/// Reusable photo picker sheet, preview screen, and full-screen viewer for chat.
library;

import 'dart:io';
import 'dart:ui' as ui;

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';

import '../../core/media/avatar_cache.dart';
import '../../core/media/pick_blocked_message.dart';
import '../../core/media/pick_guard.dart';
import '../../design/components/feedback.dart';
import '../../design/components/primitives.dart';
import '../../design/components/sheets.dart';
import '../../design/tokens.dart';
import '../../domain/chat.dart';
import '../../l10n/app_localizations.dart';

const int maxChatPhotosPerBatch = 5;
const double chatPhotoMaxDimension = 2048;
const int chatPhotoQuality = 85;

/// The photos and optional caption returned by [ChatPhotoPreviewScreen].
class ChatPhotoSelection {
  const ChatPhotoSelection({required this.files, this.caption = ''});

  final List<XFile> files;
  final String caption;
}

/// The whole way to a photo message: camera or gallery, then the preview with
/// its caption. Null when the member backs out anywhere.
Future<ChatPhotoSelection?> chooseChatPhotos(
  BuildContext context,
  WidgetRef ref,
  String recipientName,
) async {
  final source = await showChatPhotoSheet(context);
  if (!context.mounted || source == null) return null;
  final files = await pickChatPhotos(context, ref, source);
  if (!context.mounted || files.isEmpty) return null;
  final selection = await Navigator.of(context).push<ChatPhotoSelection>(
    MaterialPageRoute<ChatPhotoSelection>(
      fullscreenDialog: true,
      builder: (_) => ChatPhotoPreviewScreen(
        initialFiles: files,
        recipientName: recipientName,
      ),
    ),
  );
  return selection == null || selection.files.isEmpty ? null : selection;
}

/// Reads an image's header dimensions without decoding the full bitmap.
/// Returns `(0, 0)` if the file cannot be probed.
Future<({int width, int height})> readImageDimensions(String path) async {
  ui.ImmutableBuffer? buffer;
  ui.ImageDescriptor? descriptor;
  try {
    final bytes = await File(path).readAsBytes();
    buffer = await ui.ImmutableBuffer.fromUint8List(bytes);
    descriptor = await ui.ImageDescriptor.encoded(buffer);
    return (width: descriptor.width, height: descriptor.height);
  } on Object {
    return (width: 0, height: 0);
  } finally {
    descriptor?.dispose();
    buffer?.dispose();
  }
}

/// Opens the "Take a photo / Choose from your photos" bottom sheet.
Future<ImageSource?> showChatPhotoSheet(BuildContext context) {
  final l = L.of(context);
  return showAppSheet<ImageSource>(
    context,
    builder: (sheetContext) {
      final c = sheetContext.colors;
      return AppSheet(
        title: l.chatPhotoSheetTitle,
        showClose: false,
        footer: AppButton(
          label: l.actionCancel,
          variant: AppButtonVariant.secondary,
          expand: true,
          onPressed: () => Navigator.of(sheetContext).pop(),
        ),
        child: DecoratedBox(
          decoration: BoxDecoration(
            border: Border.all(color: c.hairline),
            borderRadius: AppRadius.rLg,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              _SheetRow(
                icon: Icons.photo_camera_outlined,
                title: l.chatPhotoTake,
                onTap: () => Navigator.of(sheetContext).pop(ImageSource.camera),
              ),
              Divider(height: 1, color: c.hairline),
              _SheetRow(
                icon: Icons.photo_library_outlined,
                title: l.chatPhotoChoose,
                subtitle: l.chatPhotoLimitHint,
                onTap: () =>
                    Navigator.of(sheetContext).pop(ImageSource.gallery),
              ),
            ],
          ),
        ),
      );
    },
  );
}

class _SheetRow extends StatelessWidget {
  const _SheetRow({
    required this.icon,
    required this.title,
    required this.onTap,
    this.subtitle,
  });

  final IconData icon;
  final String title;
  final String? subtitle;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final text = Theme.of(context).textTheme;
    return InkWell(
      onTap: onTap,
      borderRadius: AppRadius.rLg,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 56),
        child: Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: AppSpace.lg,
            vertical: AppSpace.md,
          ),
          child: Row(
            children: [
              Icon(icon, size: AppIconSize.large, color: c.textPrimary),
              const SizedBox(width: AppSpace.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(title, style: text.titleSmall),
                    if (subtitle != null)
                      Text(
                        subtitle!,
                        style: text.bodySmall?.copyWith(color: c.textSecondary),
                      ),
                  ],
                ),
              ),
              Icon(
                Icons.chevron_right_rounded,
                size: AppIconSize.large,
                color: c.textTertiary,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Picks up to [remaining] chat photos through [PickGuard] with
/// [PickPurpose.chatPhoto].
Future<List<XFile>> pickChatPhotos(
  BuildContext context,
  WidgetRef ref,
  ImageSource source, {
  int remaining = maxChatPhotosPerBatch,
}) async {
  final l = L.of(context);
  final guard = ref.read(pickGuardProvider);
  final limit = remaining.clamp(1, maxChatPhotosPerBatch);
  try {
    if (source == ImageSource.camera) {
      final single = await guard.pickImage(
        PickPurpose.chatPhoto,
        source: ImageSource.camera,
        maxWidth: chatPhotoMaxDimension,
        maxHeight: chatPhotoMaxDimension,
        imageQuality: chatPhotoQuality,
      );
      return single == null ? const [] : [single];
    }
    final picked = await guard.pickImages(
      PickPurpose.chatPhoto,
      maxWidth: chatPhotoMaxDimension,
      maxHeight: chatPhotoMaxDimension,
      imageQuality: chatPhotoQuality,
      limit: limit,
    );
    return picked.length > limit ? picked.sublist(0, limit) : picked;
  } on PickBlockedException catch (error) {
    if (context.mounted) {
      AppSnack.info(context, l.pickBlocked(error));
    }
    return const [];
  } on Object {
    if (context.mounted) {
      AppSnack.info(context, l.profilePhotoPickFailed);
    }
    return const [];
  }
}

/// Preview screen shown after picking 1–5 photos: large image, thumbnails with
/// remove buttons, optional caption, and Send.
class ChatPhotoPreviewScreen extends ConsumerStatefulWidget {
  const ChatPhotoPreviewScreen({
    required this.initialFiles,
    required this.recipientName,
    super.key,
  });

  final List<XFile> initialFiles;
  final String recipientName;

  @override
  ConsumerState<ChatPhotoPreviewScreen> createState() =>
      _ChatPhotoPreviewScreenState();
}

class _ChatPhotoPreviewScreenState
    extends ConsumerState<ChatPhotoPreviewScreen> {
  late final List<XFile> _files = List<XFile>.from(widget.initialFiles);
  final _caption = TextEditingController();
  final _pages = PageController();
  int _selected = 0;

  @override
  void dispose() {
    _caption.dispose();
    _pages.dispose();
    super.dispose();
  }

  Future<void> _addMore() async {
    final remaining = maxChatPhotosPerBatch - _files.length;
    if (remaining <= 0) return;
    final more = await pickChatPhotos(
      context,
      ref,
      ImageSource.gallery,
      remaining: remaining,
    );
    if (!mounted || more.isEmpty) return;
    setState(() {
      _files.addAll(more);
      _selected = _files.length - 1;
    });
    if (_pages.hasClients) {
      _pages.jumpToPage(_selected);
    }
  }

  void _removeAt(int index) {
    if (_files.length <= 1) {
      Navigator.of(context).pop();
      return;
    }
    setState(() {
      _files.removeAt(index);
      if (_selected >= _files.length) _selected = _files.length - 1;
    });
    if (_pages.hasClients) {
      _pages.jumpToPage(_selected);
    }
  }

  void _send() {
    if (_files.isEmpty) return;
    Navigator.of(context).pop(
      ChatPhotoSelection(
        files: List<XFile>.unmodifiable(_files),
        caption: _caption.text.trim(),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l = L.of(context);
    final c = context.colors;
    final text = Theme.of(context).textTheme;
    const background = Color(0xFF0A141A);
    const onDark = Colors.white;
    final canAddMore = _files.length < maxChatPhotosPerBatch;

    OutlineInputBorder border(Color color) => OutlineInputBorder(
      borderRadius: AppRadius.rXl,
      borderSide: BorderSide(color: color),
    );

    return Scaffold(
      backgroundColor: background,
      resizeToAvoidBottomInset: true,
      body: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: AppSpace.sm,
                vertical: AppSpace.xs,
              ),
              child: Row(
                children: [
                  IconButton(
                    onPressed: () => Navigator.of(context).pop(),
                    tooltip: l.chatPhotoCloseViewer,
                    icon: const Icon(Icons.close_rounded, color: onDark),
                    style: IconButton.styleFrom(
                      minimumSize: const Size.square(48),
                    ),
                  ),
                  const SizedBox(width: AppSpace.xs),
                  Expanded(
                    child: Text(
                      l.chatPhotoPreviewTo(widget.recipientName),
                      style: text.titleMedium?.copyWith(color: onDark),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ],
              ),
            ),
            Expanded(
              child: PageView.builder(
                controller: _pages,
                itemCount: _files.length,
                onPageChanged: (index) => setState(() => _selected = index),
                itemBuilder: (context, index) => Center(
                  child: InteractiveViewer(
                    minScale: 1,
                    maxScale: 4,
                    child: Image.file(
                      File(_files[index].path),
                      fit: BoxFit.contain,
                      errorBuilder: (_, _, _) => const Icon(
                        Icons.broken_image_outlined,
                        color: Colors.white54,
                        size: 64,
                      ),
                    ),
                  ),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(
                AppSpace.gutter,
                AppSpace.sm,
                AppSpace.gutter,
                AppSpace.md,
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (_files.length > 1 || canAddMore)
                    SizedBox(
                      height: 60,
                      child: ListView(
                        scrollDirection: Axis.horizontal,
                        children: [
                          for (var i = 0; i < _files.length; i++)
                            Padding(
                              padding: const EdgeInsetsDirectional.only(
                                end: AppSpace.sm,
                              ),
                              child: _ThumbnailTile(
                                path: _files[i].path,
                                selected: i == _selected,
                                showRemove: _files.length > 1,
                                removeLabel: l.chatPhotoRemove,
                                onTap: () {
                                  setState(() => _selected = i);
                                  _pages.jumpToPage(i);
                                },
                                onRemove: () => _removeAt(i),
                              ),
                            ),
                          if (canAddMore)
                            Semantics(
                              button: true,
                              label: l.chatPhotoAddMore,
                              child: InkWell(
                                onTap: _addMore,
                                borderRadius: AppRadius.rMd,
                                child: Container(
                                  width: 52,
                                  height: 52,
                                  decoration: BoxDecoration(
                                    borderRadius: AppRadius.rMd,
                                    border: Border.all(color: Colors.white30),
                                  ),
                                  child: const Icon(
                                    Icons.add_rounded,
                                    color: onDark,
                                  ),
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                  const SizedBox(height: AppSpace.md),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Expanded(
                        child: TextField(
                          controller: _caption,
                          maxLines: 3,
                          minLines: 1,
                          maxLength: 2000,
                          textCapitalization: TextCapitalization.sentences,
                          style: text.bodyLarge?.copyWith(color: onDark),
                          decoration: InputDecoration(
                            hintText: l.chatPhotoCaptionHint,
                            hintStyle: text.bodyLarge?.copyWith(
                              color: Colors.white60,
                            ),
                            counterText: '',
                            filled: true,
                            fillColor: Colors.white.withValues(alpha: 0.08),
                            border: border(Colors.white24),
                            enabledBorder: border(Colors.white24),
                            focusedBorder: border(c.attention),
                          ),
                        ),
                      ),
                      const SizedBox(width: AppSpace.sm),
                      IconButton.filled(
                        onPressed: _send,
                        tooltip: l.chatSend,
                        style: IconButton.styleFrom(
                          fixedSize: const Size.square(52),
                          backgroundColor: c.attention,
                          foregroundColor: background,
                        ),
                        icon: const Icon(Icons.send_rounded),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ThumbnailTile extends StatelessWidget {
  const _ThumbnailTile({
    required this.path,
    required this.selected,
    required this.showRemove,
    required this.removeLabel,
    required this.onTap,
    required this.onRemove,
  });

  final String path;
  final bool selected;
  final bool showRemove;
  final String removeLabel;
  final VoidCallback onTap;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    return Stack(
      clipBehavior: Clip.none,
      children: [
        GestureDetector(
          onTap: onTap,
          child: Container(
            width: 52,
            height: 52,
            decoration: BoxDecoration(
              borderRadius: AppRadius.rMd,
              border: Border.all(
                color: selected ? Colors.white : Colors.white24,
                width: selected ? 2 : 1,
              ),
            ),
            clipBehavior: Clip.antiAlias,
            child: Image.file(
              File(path),
              fit: BoxFit.cover,
              errorBuilder: (_, _, _) => const ColoredBox(
                color: Colors.white12,
                child: Icon(
                  Icons.broken_image_outlined,
                  color: Colors.white54,
                  size: 20,
                ),
              ),
            ),
          ),
        ),
        if (showRemove)
          PositionedDirectional(
            top: -12,
            end: -12,
            child: IconButton(
              onPressed: onRemove,
              tooltip: removeLabel,
              padding: EdgeInsets.zero,
              constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
              icon: Container(
                width: 22,
                height: 22,
                decoration: const BoxDecoration(
                  color: Colors.black87,
                  shape: BoxShape.circle,
                ),
                child: const Icon(
                  Icons.close_rounded,
                  size: 14,
                  color: Colors.white,
                ),
              ),
            ),
          ),
      ],
    );
  }
}

/// Full-screen viewer for a chat photo with pinch-to-zoom, close button, and
/// optional caption.
class ChatPhotoViewer extends StatelessWidget {
  const ChatPhotoViewer({
    this.photo,
    this.cacheKey,
    this.filePath,
    this.caption = '',
    super.key,
  }) : assert(photo != null || filePath != null);

  final ChatPhoto? photo;
  final String? cacheKey;
  final String? filePath;
  final String caption;

  @override
  Widget build(BuildContext context) {
    final l = L.of(context);
    final text = Theme.of(context).textTheme;
    final image = filePath != null
        ? Image.file(
            File(filePath!),
            fit: BoxFit.contain,
            errorBuilder: (_, _, _) => const Icon(
              Icons.broken_image_outlined,
              color: Colors.white54,
              size: 64,
            ),
          )
        : CachedNetworkImage(
            imageUrl: photo!.url,
            cacheKey:
                cacheKey ??
                chatPhotoCacheKey(
                  conversationKey: 'viewer',
                  messageId: 0,
                  url: photo!.url,
                ),
            fit: BoxFit.contain,
            placeholder: (_, _) => const Center(
              child: CircularProgressIndicator(color: Colors.white),
            ),
            errorWidget: (_, _, _) => const Icon(
              Icons.broken_image_outlined,
              color: Colors.white54,
              size: 64,
            ),
          );

    return Scaffold(
      backgroundColor: Colors.black,
      body: SafeArea(
        child: Stack(
          children: [
            Positioned.fill(
              child: Center(
                child: InteractiveViewer(
                  minScale: 1,
                  maxScale: 4,
                  child: image,
                ),
              ),
            ),
            PositionedDirectional(
              top: AppSpace.xs,
              start: AppSpace.xs,
              child: IconButton(
                onPressed: () => Navigator.of(context).pop(),
                tooltip: l.chatPhotoCloseViewer,
                style: IconButton.styleFrom(
                  minimumSize: const Size.square(48),
                  backgroundColor: Colors.black45,
                  foregroundColor: Colors.white,
                ),
                icon: const Icon(Icons.close_rounded),
              ),
            ),
            if (caption.trim().isNotEmpty)
              PositionedDirectional(
                start: 0,
                end: 0,
                bottom: 0,
                child: Container(
                  color: Colors.black54,
                  padding: const EdgeInsets.all(AppSpace.gutter),
                  child: Text(
                    caption,
                    style: text.bodyLarge?.copyWith(color: Colors.white),
                    textAlign: TextAlign.center,
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
