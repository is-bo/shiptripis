/// A page that opens on the parcel's own photo: the photo across the top of
/// the screen, and the round grounds that keep the top line's buttons readable
/// over it.
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/app_state.dart';
import '../../design/components/images.dart';
import '../../design/components/primitives.dart';
import '../../design/tokens.dart';
import '../../l10n/app_localizations.dart';

/// While it loads, and when it cannot be read, the space stays quiet unless
/// [showFailure] asks for a retry.
class ParcelPhotoHead extends ConsumerStatefulWidget {
  const ParcelPhotoHead({
    required this.requestId,
    required this.mediaId,
    this.height = 260,
    this.showFailure = false,
    this.overlay,
    super.key,
  });

  final int requestId;

  /// The request's item photo; null while the request itself is being read.
  final int? mediaId;
  final double height;
  final bool showFailure;

  /// Shown over the loaded photo only, never over an empty box or an error.
  final Widget? overlay;

  @override
  ConsumerState<ParcelPhotoHead> createState() => _ParcelPhotoHeadState();
}

class _ParcelPhotoHeadState extends ConsumerState<ParcelPhotoHead> {
  int _attempt = 0;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final photoRef = widget.mediaId == null
        ? null
        : (requestId: widget.requestId, mediaId: widget.mediaId!, small: false);
    final photo = photoRef == null
        ? null
        : ref.watch(parcelPhotoProvider(photoRef));
    final file = photo?.value;
    final failure = !widget.showFailure
        ? const SizedBox.shrink()
        : _PhotoFailure(
            onRetry: () {
              if (photoRef != null) {
                ref.invalidate(parcelPhotoProvider(photoRef));
              }
              setState(() => _attempt++);
            },
          );
    return SizedBox(
      height: widget.height,
      child: Stack(
        fit: StackFit.expand,
        children: [
          ColoredBox(color: c.surfaceSunken),
          if (file != null)
            Image.file(
              file,
              key: ValueKey('${file.path}:$_attempt'),
              fit: BoxFit.cover,
              cacheWidth: decodeWidthFor(
                context,
                MediaQuery.sizeOf(context).width,
              ),
              frameBuilder: (_, child, frame, wasSynchronouslyLoaded) {
                final image = Semantics(
                  image: true,
                  label: L.of(context).requestItemPhoto,
                  child: child,
                );
                if ((frame != null || wasSynchronouslyLoaded) &&
                    widget.overlay != null) {
                  return Stack(
                    fit: StackFit.expand,
                    children: [image, widget.overlay!],
                  );
                }
                return image;
              },
              errorBuilder: (_, _, _) =>
                  ColoredBox(color: c.surfaceSunken, child: failure),
            )
          else if (photo != null && photo.hasError)
            failure,
        ],
      ),
    );
  }
}

class _PhotoFailure extends StatelessWidget {
  const _PhotoFailure({required this.onRetry});

  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final l = L.of(context);
    final c = context.colors;
    return Center(
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          AppSpace.gutter,
          MediaQuery.paddingOf(context).top + kToolbarHeight,
          AppSpace.gutter,
          AppSpace.sm,
        ),
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.broken_image_outlined,
                size: AppIconSize.large,
                color: c.textSecondary,
              ),
              const SizedBox(height: AppSpace.xs),
              Text(
                l.photoLoadFailed,
                textAlign: TextAlign.center,
                style: Theme.of(
                  context,
                ).textTheme.bodyMedium?.copyWith(color: c.textSecondary),
              ),
              const SizedBox(height: AppSpace.xs),
              AppButton(
                label: l.actionRetry,
                icon: Icons.refresh_rounded,
                variant: AppButtonVariant.tertiary,
                expand: false,
                onPressed: onRetry,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// One button of the top line, over the photo.
class OnPhoto extends StatelessWidget {
  const OnPhoto({required this.ground, required this.child, super.key});

  final Color ground;
  final Widget child;

  @override
  Widget build(BuildContext context) => Center(
    child: Material(color: ground, shape: const CircleBorder(), child: child),
  );
}

/// The back arrow over the photo.
class PhotoBackButton extends StatelessWidget {
  const PhotoBackButton({super.key});

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsetsDirectional.only(start: AppSpace.gutter),
    child: OnPhoto(
      ground: context.colors.brand,
      child: AppIconButton(
        icon: Icons.arrow_back_rounded,
        tone: context.colors.onBrand,
        label: MaterialLocalizations.of(context).backButtonTooltip,
        onPressed: () => Navigator.of(context).maybePop(),
      ),
    ),
  );
}
