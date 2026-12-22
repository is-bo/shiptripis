import 'package:flutter/material.dart';

import '../../design/identity.dart';
import '../../design/tokens.dart';
import '../../domain/delivery_request.dart';
import 'delivery_card.dart';

/// The head of a page that says one thing about one parcel: its photo (or the
/// drawing of its kind), then the words under it. "Your parcel is first", "No
/// one took it in time".
class ParcelMoment extends StatelessWidget {
  const ParcelMoment({
    required this.requestId,
    required this.request,
    required this.title,
    this.body,
    this.isDone = false,
    super.key,
  });

  final int requestId;

  /// Null while it loads; the photo then waits behind the plain drawing.
  final DeliveryRequest? request;

  final String title;
  final String? body;

  /// A green tick on the photo's corner, and the words spoken when they
  /// appear.
  final bool isDone;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final text = Theme.of(context).textTheme;
    // Landscape: the button must not be pushed off a 390-point-tall screen.
    final low = MediaQuery.sizeOf(context).height < 560;
    final photo = ParcelThumb(
      category: request?.category ?? ItemCategory.unknown,
      requestId: requestId,
      mediaId: request?.itemPhotoMediaId,
      size: low
          ? 88
          : isDone
          ? 160
          : 128,
      showKind: false,
      load: true,
    );
    return Column(
      children: [
        SizedBox(height: isDone && !low ? AppSpace.md : 0),
        if (isDone)
          Stack(
            clipBehavior: Clip.none,
            children: [
              photo,
              PositionedDirectional(
                end: -AppSpace.md,
                bottom: -AppSpace.md,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: c.canvas,
                    shape: BoxShape.circle,
                  ),
                  child: Padding(
                    padding: const EdgeInsets.all(3),
                    child: DoneMark(size: low ? 32 : 42),
                  ),
                ),
              ),
            ],
          )
        else
          photo,
        SizedBox(height: isDone && !low ? AppSpace.xxl : AppSpace.lg),
        Semantics(
          header: true,
          liveRegion: isDone,
          child: Text(
            title,
            textAlign: TextAlign.center,
            style: text.headlineMedium,
          ),
        ),
        if (body != null) ...[
          const SizedBox(height: AppSpace.xs),
          Text(
            body!,
            textAlign: TextAlign.center,
            style: text.bodyLarge?.copyWith(color: c.textSecondary),
          ),
        ],
        const SizedBox(height: AppSpace.lg),
      ],
    );
  }
}
