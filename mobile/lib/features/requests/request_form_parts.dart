/// The pieces the posting form is laid out with: one-tap answers, the grid of
/// kinds, the parcel's photo and the last look before posting.
///
/// None of them decides anything; the rules stay in the form.
library;

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart' show XFile;

import '../../design/components/images.dart';
import '../../design/components/primitives.dart';
import '../../design/components/status.dart';
import '../../design/icons.dart';
import '../../design/tokens.dart';
import '../../domain/parcel_catalogue.dart';
import '../../l10n/app_localizations.dart';
import 'product_editor.dart';

/// One short answer in a [RequestChoices]: "Tomorrow", "In 3 days".
class RequestChoice extends StatelessWidget {
  const RequestChoice({
    required this.label,
    required this.selected,
    required this.onTap,
    this.icon,
    super.key,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final ink = selected ? c.onBrand : c.textPrimary;
    final mark = selected ? Icons.check_rounded : icon;
    return Semantics(
      button: true,
      selected: selected,
      label: label,
      onTap: onTap,
      child: ExcludeSemantics(
        child: Material(
          color: selected ? c.choice : c.surface,
          shape: RoundedRectangleBorder(
            borderRadius: AppRadius.rMd,
            side: BorderSide(color: selected ? c.choice : c.hairlineStrong),
          ),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onTap,
            child: ConstrainedBox(
              constraints: const BoxConstraints(
                minHeight: AppSpace.minTapTarget,
              ),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: AppSpace.sm,
                  vertical: AppSpace.xs,
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    if (mark != null) ...[
                      Icon(mark, size: AppIconSize.medium, color: ink),
                      const SizedBox(width: AppSpace.xs),
                    ],
                    Flexible(
                      child: Text(
                        label,
                        textAlign: TextAlign.center,
                        style: Theme.of(
                          context,
                        ).textTheme.titleSmall?.copyWith(color: ink),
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

/// Children two by two, each as tall as its neighbour; one under the other
/// when the words are enlarged. The last of an odd run takes the whole row
/// when [fillLast] is set and keeps its half otherwise.
class PairedRows extends StatelessWidget {
  const PairedRows({
    required this.children,
    this.fillLast = true,
    this.gap = AppSpace.sm,
    this.roomFor = 230,
    super.key,
  });

  final List<Widget> children;
  final bool fillLast;
  final double gap;

  /// The width a pair needs before the text is enlarged.
  final double roomFor;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) => _rows(
      constraints.maxWidth < roomFor * MediaQuery.textScalerOf(context).scale(1)
          ? 1
          : 2,
    ),
  );

  Widget _rows(int columns) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (var i = 0; i < children.length; i += columns) ...[
          if (i > 0) SizedBox(height: gap),
          if (columns == 1 || (fillLast && i + 1 == children.length))
            children[i]
          else
            IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Expanded(child: children[i]),
                  SizedBox(width: gap),
                  Expanded(
                    child: i + 1 < children.length
                        ? children[i + 1]
                        : const SizedBox.shrink(),
                  ),
                ],
              ),
            ),
        ],
      ],
    );
  }
}

/// The drawn icon of a catalogue root, or its Material one when staff added a
/// kind the app has no drawing for.
Widget _kindIcon(BuildContext context, String? token) {
  const size = 38.0;
  final glyph = switch (token) {
    'checkroom' => WasslaGlyph.clothes,
    'devices' => WasslaGlyph.electronics,
    'medication' => WasslaGlyph.medicine,
    'spa' => WasslaGlyph.beauty,
    'category' => WasslaGlyph.other,
    _ => null,
  };
  return glyph != null
      ? WasslaIcon(glyph, size: size)
      : Icon(
          token == 'description'
              ? Icons.description_outlined
              : parcelCategoryIcon(token),
          size: size,
          color: context.colors.textPrimary,
        );
}

/// One kind of parcel, as a large tile.
class ParcelKindTile extends StatelessWidget {
  const ParcelKindTile({
    required this.category,
    required this.selected,
    required this.onTap,
    super.key,
  });

  final ParcelCategory category;
  final bool selected;

  /// Null for a kind that is shown but cannot be chosen.
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final label = category.localizedLabel(Localizations.localeOf(context));
    return Semantics(
      button: true,
      selected: selected,
      enabled: onTap != null,
      label: label,
      onTap: onTap,
      child: ExcludeSemantics(
        child: DecoratedBox(
          decoration: BoxDecoration(
            borderRadius: AppRadius.card,
            boxShadow: context.elevation.card,
          ),
          child: Material(
            color: c.surface,
            shape: RoundedRectangleBorder(
              borderRadius: AppRadius.card,
              side: BorderSide(
                color: selected ? c.textPrimary : c.hairline,
                width: selected ? 2 : 1,
              ),
            ),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: onTap,
              child: Stack(
                children: [
                  ConstrainedBox(
                    constraints: const BoxConstraints(minHeight: 120),
                    child: Center(
                      child: Padding(
                        padding: const EdgeInsets.all(AppSpace.sm),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            _kindIcon(context, category.icon),
                            const SizedBox(height: AppSpace.sm),
                            FittedBox(
                              fit: BoxFit.scaleDown,
                              child: Text(
                                label,
                                style: Theme.of(context).textTheme.titleSmall,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                  if (selected)
                    PositionedDirectional(
                      top: AppSpace.sm,
                      end: AppSpace.sm,
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          color: c.textPrimary,
                          shape: BoxShape.circle,
                        ),
                        child: Padding(
                          padding: const EdgeInsets.all(3),
                          child: Icon(
                            Icons.check_rounded,
                            size: AppIconSize.small,
                            color: c.surface,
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
    );
  }
}

/// What has happened to the required item photo so far.
enum ItemPhotoState { empty, uploading, ready, failed }

/// The required photograph of the item, at the head of its card: the first
/// thing a traveler looks at. One image, not a gallery.
class ItemPhoto extends StatelessWidget {
  const ItemPhoto({
    required this.help,
    required this.state,
    required this.file,
    required this.progress,
    required this.localError,
    required this.errorText,
    required this.failureCopy,
    required this.canRetry,
    required this.busy,
    required this.onGallery,
    required this.onCamera,
    required this.onRetry,
    required this.onReplace,
    super.key,
  });

  final String help;
  final ItemPhotoState state;
  final XFile? file;
  final double progress;

  /// A refusal this device made (too large, wrong type). Always shown,
  /// because it is the answer to a tap the user just made.
  final String? localError;

  final String? errorText;
  final String? failureCopy;
  final bool canRetry;
  final bool busy;
  final VoidCallback onGallery;
  final VoidCallback onCamera;
  final VoidCallback onRetry;

  /// Opens the ways to change or remove the photo.
  final VoidCallback onReplace;

  @override
  Widget build(BuildContext context) {
    final l = L.of(context);
    final c = context.colors;
    final text = Theme.of(context).textTheme;
    final uploading = state == ItemPhotoState.uploading;
    final has = file != null || state == ItemPhotoState.ready;
    final quiet = text.bodySmall?.copyWith(color: c.textSecondary);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (has)
          _PhotoPreview(
            file: file,
            state: state,
            progress: progress,
            onReplace: busy || uploading ? null : onReplace,
          )
        else ...[
          Container(
            padding: const EdgeInsets.all(AppSpace.lg),
            decoration: BoxDecoration(
              color: c.surfaceSunken,
              borderRadius: AppRadius.rMd,
            ),
            child: Column(
              children: [
                Icon(
                  Icons.photo_camera_outlined,
                  size: 38,
                  color: c.textPrimary,
                ),
                const SizedBox(height: AppSpace.sm),
                Text(
                  l.requestItemPhotoAdd,
                  textAlign: TextAlign.center,
                  style: text.titleSmall,
                ),
                const SizedBox(height: AppSpace.xs),
                Text(help, textAlign: TextAlign.center, style: quiet),
              ],
            ),
          ),
          const SizedBox(height: AppSpace.md),
          PairedRows(
            children: [
              AppButton(
                label: l.requestItemPhotoTakePhoto,
                variant: AppButtonVariant.secondary,
                onPressed: busy ? null : onCamera,
              ),
              AppButton(
                label: l.requestItemPhotoFromGallery,
                variant: AppButtonVariant.secondary,
                onPressed: busy ? null : onGallery,
              ),
            ],
          ),
          const SizedBox(height: AppSpace.sm),
          Text(l.requestItemPhotoPrivacy, style: quiet),
        ],

        // A failed upload keeps the file and offers Retry beside it. The retry
        // carries the same idempotency key, so an attempt that actually
        // reached the server before the connection died re-attaches to that
        // row instead of creating a second one.
        if (state == ItemPhotoState.failed) ...[
          const SizedBox(height: AppSpace.md),
          InfoNotice(
            // A restored draft kept the file, not the server's last sentence.
            message: failureCopy ?? l.requestItemPhotoUploadFailed,
            tone: canRetry ? StatusTone.waiting : StatusTone.bad,
            icon: Icons.refresh_rounded,
            actionLabel: canRetry ? l.actionRetry : null,
            onAction: canRetry && !busy ? onRetry : null,
          ),
        ],
        if (localError != null) ...[
          const SizedBox(height: AppSpace.md),
          InfoNotice(
            message: localError!,
            tone: StatusTone.bad,
            icon: Icons.error_outline_rounded,
          ),
        ] else if (errorText != null && state != ItemPhotoState.failed) ...[
          const SizedBox(height: AppSpace.md),
          InfoNotice(
            message: errorText!,
            // An upload still in flight blocks the step but is nobody's
            // mistake, and colouring it as one sends the sender looking for a
            // different photograph.
            tone: uploading ? StatusTone.waiting : StatusTone.bad,
            icon: uploading
                ? Icons.hourglass_top_rounded
                : Icons.error_outline_rounded,
          ),
        ],
      ],
    );
  }
}

/// The chosen image, with the way to change it on it.
///
/// Reads from the local file rather than from the server: the bytes are on the
/// device already, and asking the API for a signed URL to show the user their
/// own photograph would be a round trip for nothing. A restored draft may hold
/// the uploaded photo without its file; the picture then gives way to a tick.
class _PhotoPreview extends StatelessWidget {
  const _PhotoPreview({
    required this.file,
    required this.state,
    required this.progress,
    required this.onReplace,
  });

  final XFile? file;
  final ItemPhotoState state;
  final double progress;
  final VoidCallback? onReplace;

  @override
  Widget build(BuildContext context) {
    final l = L.of(context);
    final c = context.colors;
    final label = switch (state) {
      ItemPhotoState.ready => l.requestItemPhotoReady,
      ItemPhotoState.uploading => l.requestItemPhotoUploading,
      ItemPhotoState.failed => l.requestItemPhotoUploadFailed,
      ItemPhotoState.empty => l.requestItemPhotoChoose,
    };
    Widget blank(IconData icon) => ColoredBox(
      color: c.surfaceSunken,
      child: Icon(icon, size: 38, color: c.textTertiary),
    );
    return ClipRRect(
      borderRadius: AppRadius.rMd,
      child: SizedBox(
        height: 184,
        child: Stack(
          fit: StackFit.expand,
          children: [
            Semantics(
              image: true,
              label: '${l.requestItemPhoto}. $label',
              liveRegion: true,
              child: ExcludeSemantics(
                child: file == null
                    ? blank(Icons.check_rounded)
                    // Decoded at the preview's width, not the photo's 2048 px;
                    // the upload still sends the file itself.
                    : LayoutBuilder(
                        builder: (context, constraints) => Image.file(
                          File(file!.path),
                          fit: BoxFit.cover,
                          cacheWidth: decodeWidthFor(
                            context,
                            constraints.maxWidth,
                          ),
                          // A picked file can be gone by the time it is drawn:
                          // a share-sheet temporary, a revoked permission.
                          errorBuilder: (_, _, _) =>
                              blank(Icons.image_not_supported_outlined),
                        ),
                      ),
              ),
            ),
            if (state == ItemPhotoState.uploading)
              ColoredBox(
                color: c.surface.withValues(alpha: 0.55),
                child: Center(
                  child: CircularProgressIndicator(
                    value: progress == 0 ? null : progress,
                    strokeWidth: 3,
                  ),
                ),
              ),
            if (onReplace case final replace?)
              PositionedDirectional(
                end: AppSpace.xs,
                bottom: AppSpace.xs,
                child: _PhotoPill(
                  label: l.requestItemPhotoReplace,
                  onTap: replace,
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// The small white button on the photo. Its look is the same in both themes
/// because the photo under it is.
class _PhotoPill extends StatelessWidget {
  const _PhotoPill({required this.label, required this.onTap});

  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Semantics(
      button: true,
      label: label,
      onTap: onTap,
      excludeSemantics: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: ConstrainedBox(
          constraints: AppSpace.tapConstraints,
          child: Center(
            widthFactor: 1,
            heightFactor: 1,
            child: Container(
              margin: const EdgeInsets.all(AppSpace.xs),
              padding: const EdgeInsets.symmetric(
                horizontal: AppSpace.md,
                vertical: AppSpace.sm,
              ),
              decoration: BoxDecoration(
                color: c.onBrand,
                borderRadius: AppRadius.rPill,
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    Icons.photo_camera_outlined,
                    size: AppIconSize.small,
                    color: c.brand,
                  ),
                  const SizedBox(width: AppSpace.xs),
                  Text(
                    label,
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: c.brand,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
