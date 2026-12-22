/// The member's profile photo on Profile (spec 21).
///
/// The picture is managed from the top of the screen: its
/// avatar is the control, and tapping it opens a sheet with only the actions
/// that apply. The notices that belong to the photo — Wassla removed it, an
/// upload failed, a picked photo waits for another try — sit in the list right
/// under it, beside the picture they talk about.
///
/// A member adds, changes and removes one optional photo. Everyone who sees
/// their first name sees it at once, guests included: there is no review step,
/// so there is no "waiting" state. Staff can remove a photo later, and then the
/// member sees that below the picture, with the reason, until they dismiss it or
/// add a new one.
///
/// The server stores a centred square, so the picture is drawn cropped to one:
/// what the member sees while uploading is what others will see.
///
/// What is picked, uploaded or refused lives in `profilePhotoProvider` and not
/// here: the Profile list is lazy, so these widgets are disposed when they
/// scroll away, and a pending upload, its outcome and its busy flag must survive
/// that. **A photo is uploaded once per press**; every retry is the member
/// pressing an action.
library;

import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';

import '../../app/profile_photo_state.dart';
import '../../design/components/feedback.dart';
import '../../design/components/images.dart';
import '../../design/components/primitives.dart';
import '../../design/components/sheets.dart';
import '../../design/components/status.dart';
import '../../design/tokens.dart';
import '../../domain/account.dart';
import '../../domain/person_photo.dart';
import '../../l10n/app_localizations.dart';
import '../common/formatters.dart';
import '../common/person_face.dart';

/// The member's photo at the top of Profile, and the way to manage it.
///
/// The whole avatar is one button. The camera badge only says it can be
/// pressed; it leaves the end of the circle to the verified tick.
class ProfilePhotoAvatar extends ConsumerStatefulWidget {
  const ProfilePhotoAvatar({
    required this.account,
    this.size = PersonFace.avatarSize,
    super.key,
  });

  final Account account;
  final double size;

  @override
  ConsumerState<ProfilePhotoAvatar> createState() => _ProfilePhotoAvatarState();
}

class _ProfilePhotoAvatarState extends ConsumerState<ProfilePhotoAvatar>
    with _PhotoActions<ProfilePhotoAvatar> {
  @override
  Account get account => widget.account;

  Future<void> _openSheet() async {
    final own = account.photo;
    final shownVersion = own?.version;
    final hasPhoto = own != null && own.isActive;
    final action = await showAppSheet<_PhotoAction>(
      context,
      builder: (sheetContext) {
        final l = L.of(sheetContext);
        return AppChoiceSheet<_PhotoAction>(
          title: l.profilePhotoTitle,
          subtitle: hasPhoto
              ? l.profilePhotoHelpActive
              : l.profilePhotoHelpEmpty,
          selected: null,
          options: [
            AppSheetOption(
              value: _PhotoAction.take,
              label: l.profilePhotoTake,
              icon: Icons.photo_camera_outlined,
            ),
            AppSheetOption(
              value: _PhotoAction.choose,
              label: l.profilePhotoChoose,
              icon: Icons.photo_library_outlined,
            ),
            // An active photo the server could not sign has no picture to
            // show, so it is not offered for viewing.
            if (own != null && own.isActive && own.photo != null)
              AppSheetOption(
                value: _PhotoAction.view,
                label: l.profilePhotoView,
                icon: Icons.visibility_outlined,
              ),
            if (hasPhoto)
              AppSheetOption(
                value: _PhotoAction.remove,
                label: l.profilePhotoRemove,
                icon: Icons.delete_outline_rounded,
              ),
          ],
        );
      },
    );
    // The sheet may have been open while the session ended and this avatar
    // went away with it.
    if (action == null || !mounted) return;
    switch (action) {
      case _PhotoAction.take:
        await _pick(ImageSource.camera);
      case _PhotoAction.choose:
        await _pick(ImageSource.gallery);
      case _PhotoAction.view:
        await _view();
      case _PhotoAction.remove:
        if (shownVersion == null) return;
        await _remove(confirm: true, shownVersion: shownVersion);
    }
  }

  /// The photo at the largest size that still leaves the screen's gutters, so
  /// the member can look at what others see. No zoom.
  Future<void> _view() async {
    final name = account.fullName.trim().isEmpty
        ? account.email
        : account.fullName;
    final available = MediaQuery.sizeOf(context).width - AppSpace.gutter * 2;
    final side = math.min(320.0, available);
    await showDialog<void>(
      context: context,
      builder: (dialogContext) {
        final l = L.of(dialogContext);
        final c = dialogContext.colors;
        return Dialog(
          backgroundColor: Colors.transparent,
          elevation: 0,
          insetPadding: const EdgeInsets.symmetric(horizontal: AppSpace.gutter),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                AppAvatar(
                  initials: initialsFor(name),
                  name: name,
                  photo: account.photo?.photo,
                  size: side,
                ),
                const SizedBox(height: AppSpace.md),
                Material(
                  color: c.surface,
                  borderRadius: AppRadius.rPill,
                  child: AppButton(
                    label: l.a11yCloseSheet,
                    variant: AppButtonVariant.tertiary,
                    expand: false,
                    onPressed: () => Navigator.of(dialogContext).pop(),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final l = L.of(context);
    final c = context.colors;
    final account = widget.account;
    final size = widget.size;
    final photo = ref.watch(profilePhotoProvider);
    final name = account.fullName.trim().isEmpty
        ? account.email
        : account.fullName;
    final picked = photo.picked;
    final uploadingPhoto = photo.uploading && picked != null;

    final Widget face;
    if (uploadingPhoto) {
      // The centred square the server will keep, drawn from the local file: the
      // bytes are on the device already. Each pick has a path of its own, so a
      // new photo is never drawn as an earlier one cached under the same name.
      face = ClipOval(
        child: Stack(
          fit: StackFit.expand,
          children: [
            Image.file(
              File(picked.path),
              key: ValueKey(picked.path),
              fit: BoxFit.cover,
              cacheWidth: decodeWidthFor(context, size),
              errorBuilder: (_, _, _) => ColoredBox(
                color: c.surfaceSunken,
                child: Icon(
                  Icons.image_not_supported_outlined,
                  color: c.textTertiary,
                ),
              ),
            ),
            ColoredBox(
              color: c.surface.withValues(alpha: 0.55),
              child: Center(
                child: SizedBox(
                  width: size * 0.45,
                  height: size * 0.45,
                  child: CircularProgressIndicator(
                    value: photo.progress == 0 ? null : photo.progress,
                    strokeWidth: 3,
                  ),
                ),
              ),
            ),
          ],
        ),
      );
    } else if (photo.removing) {
      face = ClipOval(
        child: Stack(
          fit: StackFit.expand,
          children: [
            AppAvatar(
              initials: initialsFor(name),
              name: name,
              photo: account.photo?.photo,
              size: size,
            ),
            ColoredBox(
              color: c.surface.withValues(alpha: 0.55),
              child: Center(
                child: SizedBox(
                  width: size * 0.45,
                  height: size * 0.45,
                  child: const CircularProgressIndicator(strokeWidth: 3),
                ),
              ),
            ),
          ],
        ),
      );
    } else {
      face = AppAvatar(
        initials: initialsFor(name),
        name: name,
        photo: account.photo?.photo,
        size: size,
        isVerified: account.isKycVerified,
      );
    }

    return KeyedSubtree(
      // The control belongs to the version it was drawn for: when the shown
      // photo changes, a press still held ends instead of running its callback
      // against the new state.
      key: ValueKey(account.photo?.version ?? 'none'),
      child: Semantics(
        container: true,
        button: true,
        enabled: !photo.busy,
        label: uploadingPhoto ? l.profilePhotoUploading : l.profilePhotoTitle,
        liveRegion: uploadingPhoto,
        onTap: photo.busy ? null : _openSheet,
        excludeSemantics: true,
        child: SizedBox(
          width: size,
          height: size,
          child: Stack(
            clipBehavior: Clip.none,
            children: [
              Material(
                type: MaterialType.transparency,
                child: InkWell(
                  customBorder: const CircleBorder(),
                  onTap: photo.busy ? null : _openSheet,
                  child: face,
                ),
              ),
              if (!photo.uploading && !photo.removing)
                PositionedDirectional(
                  bottom: -2,
                  start: account.isKycVerified ? -2 : null,
                  end: account.isKycVerified ? null : -2,
                  child: ExcludeSemantics(
                    child: Container(
                      padding: const EdgeInsets.all(AppSpace.xs),
                      decoration: BoxDecoration(
                        color: c.canvas,
                        shape: BoxShape.circle,
                        border: Border.all(color: c.hairline, width: 1.5),
                      ),
                      child: Icon(
                        Icons.photo_camera_rounded,
                        size: size * 0.26,
                        color: c.brandStrong,
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// What the photo has to say about itself, directly under the picture:
/// Wassla's removal and its reason, a failure with its retry or dismissal, and
/// the pending photo's discard. Nothing to say draws nothing.
class ProfilePhotoNotices extends ConsumerStatefulWidget {
  const ProfilePhotoNotices({required this.account, super.key});

  final Account account;

  @override
  ConsumerState<ProfilePhotoNotices> createState() =>
      _ProfilePhotoNoticesState();
}

class _ProfilePhotoNoticesState extends ConsumerState<ProfilePhotoNotices>
    with _PhotoActions<ProfilePhotoNotices> {
  @override
  Account get account => widget.account;

  @override
  Widget build(BuildContext context) {
    final l = L.of(context);
    final photo = ref.watch(profilePhotoProvider);
    final own = account.photo;
    // The photo, or the notice for it, this build of the notices is drawn for.
    final shown = own?.version;
    final removedByWassla = own != null && own.isRemoved;
    final failure = photo.phase == ProfilePhotoPhase.failed
        ? photo.failure
        : null;
    final discardable = photo.picked != null && !photo.uploading;

    if (!removedByWassla && failure == null && !discardable) {
      return const SizedBox.shrink();
    }

    return KeyedSubtree(
      key: ValueKey(shown ?? 'none'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const SizedBox(height: AppSpace.md),
          if (removedByWassla)
            InfoNotice(
              title: l.profilePhotoWassla,
              message: _removedMessage(l, own),
              tone: StatusTone.bad,
              icon: Icons.no_photography_outlined,
              actionLabel: l.profilePhotoDismiss,
              onAction: photo.busy || shown == null
                  ? null
                  : () => _remove(confirm: false, shownVersion: shown),
            ),
          if (removedByWassla && failure != null)
            const SizedBox(height: AppSpace.md),
          if (failure != null)
            InfoNotice(
              message: _failureCopy(l, failure),
              tone: failure.canRetry ? StatusTone.waiting : StatusTone.bad,
              icon: switch (failure) {
                ProfilePhotoFailure.offline => Icons.wifi_off_rounded,
                ProfilePhotoFailure.storageUnavailable ||
                ProfilePhotoFailure.general => Icons.cloud_off_rounded,
                _ => Icons.error_outline_rounded,
              },
              // Nothing else would clear a failure that cannot be retried.
              actionLabel: failure.canRetry
                  ? l.actionRetry
                  : l.profilePhotoDismiss,
              onAction: photo.busy
                  ? null
                  : failure.canRetry
                  ? _upload
                  : _controller.discard,
            ),
          if (discardable) ...[
            const SizedBox(height: AppSpace.sm),
            AppButton(
              label: l.profilePhotoDiscard,
              variant: AppButtonVariant.tertiary,
              icon: Icons.close_rounded,
              onPressed: photo.busy ? null : _controller.discard,
            ),
          ],
        ],
      ),
    );
  }
}

/// The photo actions both widgets share. The controller is read here, never
/// owned: a pending upload must outlive a widget that scrolls away.
mixin _PhotoActions<T extends ConsumerStatefulWidget> on ConsumerState<T> {
  /// The member whose photo this is.
  Account get account;

  ProfilePhotoController get _controller =>
      ref.read(profilePhotoProvider.notifier);

  Future<void> _pick(ImageSource source) async {
    final l = L.of(context);
    final saved = await _controller.pick(
      source,
      shownVersion: account.photo?.version,
    );
    if (saved && mounted) AppSnack.success(context, l.profilePhotoUpdated);
  }

  Future<void> _upload() async {
    final l = L.of(context);
    final saved = await _controller.upload(
      shownVersion: account.photo?.version,
    );
    if (saved && mounted) AppSnack.success(context, l.profilePhotoUpdated);
  }

  /// [shownVersion] is the photo the control was drawn for, so a photo the
  /// member put up elsewhere meanwhile is not removed in its place.
  Future<void> _remove({
    required bool confirm,
    required String shownVersion,
  }) async {
    final l = L.of(context);
    if (ref.read(profilePhotoProvider).busy) return;
    if (confirm) {
      final ok = await confirmAction(
        context,
        title: l.profilePhotoRemoveTitle,
        body: l.profilePhotoRemoveBody,
        confirmLabel: l.profilePhotoRemove,
        isDestructive: true,
      );
      if (!ok || !mounted) return;
    }
    final removal = await _controller.remove(shownVersion: shownVersion);
    if (!mounted) return;
    final error = removal.error;
    if (error != null) {
      AppSnack.failure(context, error);
    } else if (removal.isDone && confirm) {
      AppSnack.success(context, l.profilePhotoRemoved);
    }
  }
}

/// What the photo sheet can ask for.
enum _PhotoAction { take, choose, view, remove }

String _failureCopy(L l, ProfilePhotoFailure failure) => switch (failure) {
  ProfilePhotoFailure.tooLarge => l.profilePhotoTooLarge,
  ProfilePhotoFailure.unsupported => l.profilePhotoTypeNotAllowed,
  ProfilePhotoFailure.accountInactive => l.profilePhotoAccountInactive,
  ProfilePhotoFailure.storageUnavailable => l.profilePhotoStorageUnavailable,
  ProfilePhotoFailure.offline => l.profilePhotoOffline,
  ProfilePhotoFailure.general => l.profilePhotoFailed,
  ProfilePhotoFailure.photoChanged => l.profilePhotoChanged,
  ProfilePhotoFailure.unreadable => l.profilePhotoUnreadable,
  ProfilePhotoFailure.pickFailed => l.profilePhotoPickFailed,
  ProfilePhotoFailure.pickBlocked => l.photoPickBlocked,
  ProfilePhotoFailure.pickUncertain => l.profilePhotoUncertain,
  ProfilePhotoFailure.prepareFailed => l.profilePhotoPrepareFailed,
};

/// What Wassla said, or the generic sentence when it gave no reason.
String _removedMessage(L l, OwnPhoto photo) {
  final reason = photo.reason?.trim() ?? '';
  return reason.isEmpty
      ? l.profilePhotoWasslaBody
      // The reason is staff's own words, in any language: isolated, so it
      // cannot reorder the label around it in a right-to-left sentence.
      : '${l.profilePhotoWasslaBody}\n'
            '${l.profilePhotoWasslaReason('\u2068$reason\u2069')}';
}
