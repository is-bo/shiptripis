/// Shared change table and fixed-size photo tiles for pickup difference pages.
library;

import 'dart:io' show File;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart' show ImageSource, XFile;

import '../../app/app_state.dart';
import '../../core/api/api_exception.dart';
import '../../core/api/error_codes.dart';
import '../../core/format/locale_formats.dart';
import '../../core/media/photo_prepare.dart' show readHead, sniffImageType;
import '../../core/media/pick_blocked_message.dart';
import '../../core/media/pick_guard.dart';
import '../../core/session/session.dart';
import '../../design/components/images.dart';
import '../../design/components/primitives.dart';
import '../../design/tokens.dart';
import '../../domain/deal.dart';
import '../../domain/delivery_request.dart' show ItemCategory;
import '../../domain/handover.dart';
import '../../domain/parcel_catalogue.dart';
import '../../l10n/app_localizations.dart';
import '../chat/chat_photo.dart';
import '../common/formatters.dart';
import '../requests/request_labels.dart';

const double differencePhotoTileHeight = 178;

typedef PickedDifferencePhoto = ({XFile file, DateTime takenAt});

/// A new photo from the camera, or null when none was taken or the member has
/// gone; [onError] gets the words for a photo that cannot be used. The phone's
/// own code makes it small, so Dart never decodes the full picture.
Future<XFile?> takeParcelPhoto(
  BuildContext context,
  WidgetRef ref, {
  required PickPurpose purpose,
  required ValueChanged<String> onError,
}) async {
  final l = L.of(context);
  final session = ref.read(accountSessionProvider);
  bool gone() =>
      !context.mounted ||
      session == null ||
      ref.read(accountSessionProvider) != session;
  if (gone()) return null;
  try {
    final picked = await ref
        .read(pickGuardProvider)
        .pickImage(
          purpose,
          source: ImageSource.camera,
          maxWidth: 1600,
          maxHeight: 1600,
          imageQuality: 85,
        );
    if (picked == null) return null;
    final size = await picked.length();
    final type = sniffImageType(await readHead(picked.path));
    if (gone()) return null;
    if (size > 10 * 1024 * 1024) {
      onError(l.takeDifferentErrorPhotoTooLarge);
      return null;
    }
    if (type != 'image/jpeg' && type != 'image/png') {
      onError(l.problemPhotoInvalid);
      return null;
    }
    return picked;
  } on PickBlockedException catch (error) {
    if (!gone()) onError(l.pickBlocked(error));
  } on Exception {
    if (!gone()) onError(l.profilePhotoPickFailed);
  }
  return null;
}

/// Table showing only what changed from the posted parcel, plus "Price / No
/// change". Screen readers hear "Label: was X, now Y".
class DifferenceChangesCard extends StatelessWidget {
  const DifferenceChangesCard({
    required this.deal,
    required this.difference,
    super.key,
  });

  final Deal deal;
  final PickupDifference difference;

  @override
  Widget build(BuildContext context) {
    final l = L.of(context);
    final locale = Localizations.localeOf(context);
    final rows = <Widget>[];

    void addRow(Widget row) {
      if (rows.isNotEmpty) rows.add(const Divider(height: 1));
      rows.add(row);
    }

    if (difference.packagingChanged) {
      addRow(
        _ChangeRow(
          label: l.takeDifferentChipPackaging,
          after: l.confirmDifferencePackagingChanged,
        ),
      );
    }
    if (difference.items != null) {
      addRow(
        _ChangeRow(
          label: l.takeDifferentItemsLabel,
          before: difference.postedItems?.toString(),
          after: '${difference.items}',
        ),
      );
    }
    if (difference.weightKg != null) {
      addRow(
        _ChangeRow(
          label: l.takeDifferentWeightLabel,
          before: difference.postedWeightKg == null
              ? null
              : formatWeight(context, difference.postedWeightKg),
          after: formatWeight(context, difference.weightKg),
        ),
      );
    }
    if (difference.category != null) {
      final products = deal.parcel?.products ?? const <ParcelProduct>[];
      final postedCategory = products.length == 1
          ? productSnapshotLabel(locale, products.single)
          : (deal.parcel != null &&
                    deal.parcel!.category != ItemCategory.unknown
                ? itemCategoryLabel(l, deal.parcel!.category)
                : null);
      final newCategory =
          difference.categoryLabels?.localizedLabel(locale) ?? '';
      addRow(
        _ChangeRow(
          label: l.confirmDifferenceItemLabel,
          before: postedCategory,
          after: newCategory.isNotEmpty ? newCategory : difference.category!,
        ),
      );
    }
    addRow(
      _ChangeRow(
        label: l.confirmDifferencePriceLabel,
        after: l.confirmDifferencePriceNoChange,
      ),
    );

    return AppCard(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpace.lg,
        vertical: AppSpace.xs,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: rows,
      ),
    );
  }
}

class _ChangeRow extends StatelessWidget {
  const _ChangeRow({required this.label, required this.after, this.before});

  final String label;
  final String? before;
  final String after;

  @override
  Widget build(BuildContext context) {
    final l = L.of(context);
    final c = context.colors;
    final text = Theme.of(context).textTheme;
    final hasBefore = before != null && before!.isNotEmpty;

    final row = Padding(
      padding: const EdgeInsets.symmetric(vertical: AppSpace.md),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.baseline,
        textBaseline: TextBaseline.alphabetic,
        children: [
          Expanded(
            child: Text(
              label,
              style: text.bodyMedium?.copyWith(color: c.textSecondary),
            ),
          ),
          const SizedBox(width: AppSpace.md),
          Expanded(
            flex: 2,
            child: Text.rich(
              TextSpan(
                children: [
                  if (hasBefore)
                    TextSpan(
                      text: before,
                      style: text.bodyMedium?.copyWith(
                        color: c.textSecondary,
                        decoration: TextDecoration.lineThrough,
                      ),
                    ),
                  if (hasBefore) const TextSpan(text: '  '),
                  TextSpan(text: after, style: text.titleSmall),
                ],
              ),
              textAlign: TextAlign.end,
            ),
          ),
        ],
      ),
    );
    if (!hasBefore) return row;
    return Semantics(
      label: l.differenceChangedA11y(label, before!, after),
      excludeSemantics: true,
      child: row,
    );
  }
}

class _PhotoTag extends StatelessWidget {
  const _PhotoTag({required this.label, required this.accent});

  final String label;
  final bool accent;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final text = Theme.of(context).textTheme;
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpace.sm + 2,
        vertical: AppSpace.xs,
      ),
      decoration: BoxDecoration(
        color: accent ? c.accent : c.successSoft,
        borderRadius: AppRadius.rPill,
      ),
      child: Text(
        label,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: text.labelSmall?.copyWith(
          color: accent ? c.onAccent : c.onSuccessSoft,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }
}

class PostedPhotoTile extends ConsumerWidget {
  const PostedPhotoTile({
    required this.requestId,
    required this.pillLabel,
    this.showGoneIfMissing = false,
    this.openViewer = false,
    super.key,
  });

  final int? requestId;
  final String pillLabel;
  final bool showGoneIfMissing;
  final bool openViewer;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = L.of(context);
    final c = context.colors;
    final request = requestId == null
        ? null
        : ref.watch(requestDetailProvider(requestId!));
    final mediaId = request?.value?.itemPhotoMediaId;
    final photoRef = requestId != null && mediaId != null
        ? (requestId: requestId!, mediaId: mediaId, small: false)
        : null;
    final photo = photoRef == null
        ? null
        : ref.watch(parcelPhotoProvider(photoRef));
    final file = photo?.value;
    final expired = _isMediaExpired(photo?.error);
    final missing =
        showGoneIfMissing &&
        (expired ||
            requestId == null ||
            (request != null && !request.isLoading && mediaId == null));

    return _FixedPhotoBox(
      pill: _PhotoTag(label: pillLabel, accent: false),
      onTap: openViewer && file != null
          ? () => _openFileViewer(context, file)
          : null,
      child: missing
          ? _GonePhotoBody(label: l.photoNoLongerKept)
          : file != null
          ? LayoutBuilder(
              builder: (context, box) => Image.file(
                file,
                fit: BoxFit.cover,
                cacheWidth: decodeWidthFor(context, box.maxWidth),
                errorBuilder: (_, _, _) => Center(
                  child: Icon(
                    Icons.broken_image_outlined,
                    color: c.textTertiary,
                  ),
                ),
              ),
            )
          : photo != null && photo.hasError
          ? _RetryPhotoBody(
              onRetry: () => ref.invalidate(parcelPhotoProvider(photoRef!)),
            )
          : const SizedBox.shrink(),
    );
  }
}

class DifferencePhotoTile extends ConsumerStatefulWidget {
  const DifferencePhotoTile({
    required this.dealId,
    required this.difference,
    required this.pillLabel,
    this.showRetry = false,
    this.openViewer = false,
    this.onVisibleChanged,
    super.key,
  });

  final int dealId;
  final PickupDifference difference;
  final String pillLabel;
  final bool showRetry;
  final bool openViewer;
  final ValueChanged<bool>? onVisibleChanged;

  @override
  ConsumerState<DifferencePhotoTile> createState() =>
      _DifferencePhotoTileState();
}

class _DifferencePhotoTileState extends ConsumerState<DifferencePhotoTile> {
  bool _reportedVisible = false;

  void _reportVisible(bool visible) {
    if (_reportedVisible == visible) return;
    _reportedVisible = visible;
    final cb = widget.onVisibleChanged;
    if (cb == null) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) cb(visible);
    });
  }

  @override
  void didUpdateWidget(DifferencePhotoTile old) {
    super.didUpdateWidget(old);
    if (old.difference.id != widget.difference.id ||
        old.difference.hasPhoto != widget.difference.hasPhoto) {
      _reportVisible(false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = L.of(context);
    if (!widget.difference.hasPhoto) {
      _reportVisible(false);
      return _FixedPhotoBox(
        pill: _PhotoTag(label: widget.pillLabel, accent: true),
        child: _GonePhotoBody(label: l.photoNoLongerKept),
      );
    }
    final photoRef = (
      dealId: widget.dealId,
      differenceId: widget.difference.id,
    );
    final photo = ref.watch(differencePhotoProvider(photoRef));
    final file = photo.value;
    if (photo.hasError) {
      _reportVisible(false);
      final expired = _isMediaExpired(photo.error);
      return _FixedPhotoBox(
        pill: _PhotoTag(label: widget.pillLabel, accent: true),
        child: expired
            ? _GonePhotoBody(label: l.photoNoLongerKept)
            : widget.showRetry
            ? _RetryPhotoBody(
                onRetry: () =>
                    ref.invalidate(differencePhotoProvider(photoRef)),
              )
            : const SizedBox.shrink(),
      );
    }
    if (file == null) {
      _reportVisible(false);
      return _FixedPhotoBox(
        pill: _PhotoTag(label: widget.pillLabel, accent: true),
        child: const Center(child: CircularProgressIndicator.adaptive()),
      );
    }
    return _FixedPhotoBox(
      pill: _PhotoTag(label: widget.pillLabel, accent: true),
      onTap: widget.openViewer ? () => _openFileViewer(context, file) : null,
      child: LayoutBuilder(
        builder: (context, box) => Image.file(
          file,
          fit: BoxFit.cover,
          cacheWidth: decodeWidthFor(context, box.maxWidth),
          frameBuilder: (_, child, frame, wasSynchronouslyLoaded) {
            if (frame != null || wasSynchronouslyLoaded) {
              _reportVisible(true);
            }
            return child;
          },
          errorBuilder: (_, _, _) {
            _reportVisible(false);
            return widget.showRetry
                ? _RetryPhotoBody(
                    onRetry: () =>
                        ref.invalidate(differencePhotoProvider(photoRef)),
                  )
                : const SizedBox.shrink();
          },
        ),
      ),
    );
  }
}

class CameraPhotoTile extends StatelessWidget {
  const CameraPhotoTile({required this.photo, required this.onTap, super.key});

  final PickedDifferencePhoto? photo;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final l = L.of(context);
    final c = context.colors;
    final text = Theme.of(context).textTheme;
    final locale = Localizations.localeOf(context);
    final current = photo;

    if (current == null) {
      return Semantics(
        button: true,
        label: l.takeDifferentTakePhoto,
        onTap: onTap,
        child: ExcludeSemantics(
          child: SizedBox(
            height: differencePhotoTileHeight,
            child: Material(
              color: c.surfaceSunken,
              borderRadius: AppRadius.rLg,
              clipBehavior: Clip.antiAlias,
              child: InkWell(
                onTap: onTap,
                borderRadius: AppRadius.rLg,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    borderRadius: AppRadius.rLg,
                    border: Border.all(color: c.hairlineStrong),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.all(AppSpace.md),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(
                          Icons.photo_camera_outlined,
                          size: AppIconSize.large + AppSpace.xs,
                          color: c.brandInk,
                        ),
                        const SizedBox(height: AppSpace.sm),
                        Text(
                          l.takeDifferentTakePhoto,
                          textAlign: TextAlign.center,
                          style: text.titleSmall,
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
    }

    final tag = l.takeDifferentYourPhotoAt(
      LocaleFormats.time(locale, current.takenAt),
    );
    return Semantics(
      button: true,
      label: '$tag. ${l.takeDifferentRetakePhoto}',
      onTap: onTap,
      child: ExcludeSemantics(
        child: _FixedPhotoBox(
          pill: _PhotoTag(label: tag, accent: true),
          onTap: onTap,
          child: LayoutBuilder(
            builder: (context, box) => Image.file(
              File(current.file.path),
              fit: BoxFit.cover,
              cacheWidth: decodeWidthFor(context, box.maxWidth),
              errorBuilder: (_, _, _) => Center(
                child: Icon(Icons.broken_image_outlined, color: c.textTertiary),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _FixedPhotoBox extends StatelessWidget {
  const _FixedPhotoBox({required this.child, required this.pill, this.onTap});

  final Widget child;
  final Widget pill;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final content = SizedBox(
      height: differencePhotoTileHeight,
      child: ClipRRect(
        borderRadius: AppRadius.rLg,
        child: Stack(
          fit: StackFit.expand,
          children: [
            ColoredBox(color: c.surfaceSunken, child: child),
            PositionedDirectional(
              start: AppSpace.sm,
              end: AppSpace.sm,
              bottom: AppSpace.sm,
              child: Align(
                alignment: AlignmentDirectional.centerStart,
                child: pill,
              ),
            ),
          ],
        ),
      ),
    );
    if (onTap == null) return content;
    return InkWell(onTap: onTap, borderRadius: AppRadius.rLg, child: content);
  }
}

class _GonePhotoBody extends StatelessWidget {
  const _GonePhotoBody({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Center(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(
          AppSpace.sm,
          AppSpace.sm,
          AppSpace.sm,
          AppSpace.x3l,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.hide_image_outlined, color: c.textTertiary),
            const SizedBox(height: AppSpace.xs),
            Text(
              label,
              textAlign: TextAlign.center,
              style: Theme.of(
                context,
              ).textTheme.bodySmall?.copyWith(color: c.textSecondary),
            ),
          ],
        ),
      ),
    );
  }
}

class _RetryPhotoBody extends StatelessWidget {
  const _RetryPhotoBody({required this.onRetry});

  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final l = L.of(context);
    final c = context.colors;
    return Center(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(
          AppSpace.sm,
          AppSpace.sm,
          AppSpace.sm,
          AppSpace.x3l,
        ),
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.broken_image_outlined, color: c.textSecondary),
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

bool _isMediaExpired(Object? error) =>
    error is ApiException &&
    (error.code == ApiErrorCode.mediaExpired ||
        error.kind == ApiFailureKind.gone ||
        error.statusCode == 410);

void _openFileViewer(BuildContext context, File file) {
  Navigator.of(context).push(
    MaterialPageRoute<void>(
      fullscreenDialog: true,
      builder: (_) => ChatPhotoViewer(filePath: file.path),
    ),
  );
}
