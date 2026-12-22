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

/// While it loads, and when it cannot be read, the space stays quiet: every
/// fact is on the page below.
class ParcelPhotoHead extends ConsumerWidget {
  const ParcelPhotoHead({
    required this.requestId,
    required this.mediaId,
    this.height = 260,
    super.key,
  });

  final int requestId;

  /// The request's item photo; null while the request itself is being read.
  final int? mediaId;
  final double height;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.colors;
    final url = mediaId == null
        ? null
        : ref
              .watch(
                parcelPhotoUrlProvider((
                  requestId: requestId,
                  mediaId: mediaId!,
                )),
              )
              .value;
    return Semantics(
      image: true,
      label: L.of(context).requestItemPhoto,
      child: SizedBox(
        height: height,
        child: Stack(
          fit: StackFit.expand,
          children: [
            ColoredBox(color: c.surfaceSunken),
            if (url != null)
              Image.network(
                url,
                fit: BoxFit.cover,
                cacheWidth: decodeWidthFor(
                  context,
                  MediaQuery.sizeOf(context).width,
                ),
                errorBuilder: (_, _, _) => const SizedBox.shrink(),
              ),
          ],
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
