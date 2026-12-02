/// The member's profile photo: picking, preparing, uploading and removing.
///
/// This lives in a provider and not in the Profile screen's state because the
/// screen is a lazy list: scrolling the photo section away disposes it, and a
/// pending upload, its outcome and the busy flag must outlive that. The
/// provider lives in the member's container, which the member boundary
/// disposes when the sign-in ends (rule S-4), so nothing here outlives its
/// member.
///
/// **An upload is sent once per press.** Nothing here retries one: not on a
/// failure, not on a reconnect, and (see `ApiClient.upload`) not after a token
/// refresh. A retry is the member pressing a button, and each press is a new
/// upload.
///
/// **A step belongs to the press that started it.** Every step of a pick, its
/// preparation and its upload checks, after each wait, that this controller is
/// still mounted and that no later press or discard has moved the epoch; if
/// not, the step stops and writes nothing. Only the operation that owns the
/// state ever starts it over. And the photo that comes back from the picker is
/// used only when [PickGuard] can vouch for it: this flow never recovers a
/// photo the phone lost when it ended the app, and never receives one that may
/// have been meant for another pick.
///
/// **The account snapshot owns the photo shown** (rule R9): a successful
/// upload or removal makes the session read `/api/me` again, and nothing here
/// sets the account's photo from the write's own answer.
library;

import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart' show PlatformException;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';

import '../core/api/api_exception.dart';
import '../core/api/error_codes.dart';
import '../core/media/photo_prepare.dart';
import '../core/media/pick_guard.dart';
import '../core/session/session.dart';
import 'discovery_state.dart';

/// The server's ceiling for a profile photo. The prepared JPEG is far below
/// it; the check is kept so an unexpected file is never sent.
const _maxPhotoBytes = 10 * 1024 * 1024;

/// Opens the device's camera or photo library and returns the original.
typedef ProfilePhotoPicker = Future<XFile?> Function(ImageSource source);

/// Downscales a picked file and returns the path of the JPEG it wrote.
typedef ProfilePhotoPreparer = Future<String> Function(String sourcePath);

/// The picker, behind a provider: the seam a widget test overrides, because a
/// test runner has no camera. It asks for the original: the native step that
/// follows downscales it without decoding all of it. (Who the pick belongs to
/// is [PickGuard]'s business, and the controller's, not this seam's.)
final profilePhotoPickerProvider = Provider<ProfilePhotoPicker>(
  (ref) =>
      (source) => ref.read(imagePickerProvider).pickImage(source: source),
);

/// The platform's one method for preparing a photo (`wassla/photo_prepare`).
final profilePhotoPreparerProvider = Provider<ProfilePhotoPreparer>(
  (ref) => prepareProfilePhoto,
);

/// Why a photo did not go up, as the member needs to hear it.
enum ProfilePhotoFailure {
  tooLarge,
  unsupported,
  accountInactive,
  storageUnavailable,
  offline,
  general,

  /// The picked file could not be read (the phone cleared it): pick again.
  unreadable,

  /// The camera or library would not open: usually a refused permission.
  pickFailed,

  /// The pick could not be given an owner in secure storage, so no picker was
  /// opened.
  pickBlocked,

  /// The picker answered, but not provably for this press (an earlier pick may
  /// have been the one that answered): the photo was not used. Pick again.
  pickUncertain,

  /// The platform could not get the photo ready (memory, a write): not the
  /// picture's fault, so a different attempt may work.
  prepareFailed,

  /// The photo (or removal notice) changed on the server (another device, or a
  /// staff removal) since this screen was drawn. The account is read again to
  /// show the current one; the prepared photo is kept, and a retry replaces
  /// what is shown now.
  photoChanged;

  /// The same file may succeed if the member presses the button again.
  bool get canRetry =>
      this == storageUnavailable ||
      this == offline ||
      this == general ||
      this == photoChanged;

  /// Reads the server's refusal. **Any 413 is "too large"**, whatever its
  /// body: the edge proxy refuses an oversized body with no JSON at all.
  static ProfilePhotoFailure of(ApiException error) {
    if (error.statusCode == 413 ||
        error.code == ApiErrorCode.profilePhotoTooLarge) {
      return tooLarge;
    }
    if (error.statusCode == 415 ||
        error.code == ApiErrorCode.profilePhotoMediaTypeUnsupported) {
      return unsupported;
    }
    if (error.code == ApiErrorCode.accountInactive) return accountInactive;
    if (error.code == ApiErrorCode.profilePhotoStorageUnavailable) {
      return storageUnavailable;
    }
    if (error.code == ApiErrorCode.profilePhotoChanged) return photoChanged;
    return switch (error.kind) {
      ApiFailureKind.offline || ApiFailureKind.timeout => offline,
      _ => general,
    };
  }
}

enum ProfilePhotoPhase { idle, uploading, failed }

/// How [ProfilePhotoController.remove] ended: it worked, the server refused
/// ([error]), or a newer photo is on the server and nothing was removed (the
/// screen says nothing; the profile is being read again).
@immutable
class ProfilePhotoRemoval {
  const ProfilePhotoRemoval.done() : error = null, isStale = false;
  const ProfilePhotoRemoval.stale() : error = null, isStale = true;
  const ProfilePhotoRemoval.failed(ApiException this.error) : isStale = false;

  final ApiException? error;
  final bool isStale;

  bool get isDone => error == null && !isStale;
}

/// A prepared file waiting to go up, or that failed and can go up again.
@immutable
class PickedPhoto {
  const PickedPhoto({
    required this.path,
    required this.contentType,
    required this.fileName,
  });

  /// A JPEG (or whatever its bytes say it is) at a path used for this pick
  /// only.
  final String path;

  /// Read from the file's first bytes, never from its name.
  final String contentType;
  final String fileName;
}

@immutable
class ProfilePhotoState {
  const ProfilePhotoState({
    this.phase = ProfilePhotoPhase.idle,
    this.failure,
    this.picked,
    this.progress = 0,
    this.removing = false,
    this.picking = false,
  });

  final ProfilePhotoPhase phase;
  final ProfilePhotoFailure? failure;
  final PickedPhoto? picked;
  final double progress;
  final bool removing;

  /// The camera or library is open, or about to be: reserved at the first tap,
  /// so a second tap cannot open it again.
  final bool picking;

  bool get uploading => phase == ProfilePhotoPhase.uploading;
  bool get busy => uploading || removing || picking;

  ProfilePhotoState copyWith({
    ProfilePhotoPhase? phase,
    ProfilePhotoFailure? failure,
    bool clearFailure = false,
    PickedPhoto? picked,
    bool clearPicked = false,
    double? progress,
    bool? removing,
    bool? picking,
  }) => ProfilePhotoState(
    phase: phase ?? this.phase,
    failure: clearFailure ? null : failure ?? this.failure,
    picked: clearPicked ? null : picked ?? this.picked,
    progress: progress ?? this.progress,
    removing: removing ?? this.removing,
    picking: picking ?? this.picking,
  );
}

final profilePhotoProvider =
    NotifierProvider<ProfilePhotoController, ProfilePhotoState>(
      ProfilePhotoController.new,
    );

/// The epoch a press began in. A step that finds the epoch moved (a discard,
/// a newer press) or the container gone is not live and writes nothing.
typedef _Launch = int;

class ProfilePhotoController extends Notifier<ProfilePhotoState> {
  /// Every prepared file this controller made and has not yet deleted.
  final _owned = <String>{};

  /// The file an upload is reading right now: not deleted until the upload
  /// has finished with it.
  String? _uploadingPath;

  /// Moves whenever the member discards the photo or makes a newer press, so a
  /// step that began before cannot be mistaken for one that began after.
  int _epoch = 0;

  @override
  ProfilePhotoState build() {
    _epoch++;
    ref.onDispose(_deleteOwned);
    return const ProfilePhotoState();
  }

  void _deleteOwned() {
    for (final path in _owned.toList()) {
      if (path == _uploadingPath) continue;
      _owned.remove(path);
      try {
        File(path).deleteSync();
      } on FileSystemException {
        // Already gone.
      }
    }
  }

  /// The launch of a press, in an epoch of its own, so that whatever an
  /// earlier press left waiting can no longer reset what this one is doing.
  _Launch _launch() => ++_epoch;

  /// Still what [launch] began under: this controller mounted, and no later
  /// press or discard since.
  bool _live(_Launch launch) => ref.mounted && launch == _epoch;

  /// Opens the camera or library, prepares what comes back, and uploads it.
  /// Returns true when the photo was saved.
  ///
  /// [shownVersion] is the photo (or removal notice) the screen was drawn
  /// from, null when the member has none: the upload replaces exactly that.
  Future<bool> pick(ImageSource source, {String? shownVersion}) async {
    if (state.busy) return false;
    final launch = _launch();
    // Reserved before the first await: a second tap finds it taken, and only
    // this call writes and clears the pick's marker.
    state = state.copyWith(picking: true);
    XFile? picked;
    try {
      picked = await ref
          .read(pickGuardProvider)
          .run(
            PickPurpose.profilePhoto,
            () => ref.read(profilePhotoPickerProvider)(source),
            // Asked last, just before the picker would open: a member who
            // signed out or pressed again while the marker was being written
            // never has a picker opened for them.
            proceed: () => _live(launch),
          );
    } on PickBlockedException catch (error) {
      if (_live(launch)) {
        _fail(
          error.uncertain
              ? ProfilePhotoFailure.pickUncertain
              : ProfilePhotoFailure.pickBlocked,
        );
      }
      return false;
    } on PlatformException {
      if (_live(launch)) _fail(ProfilePhotoFailure.pickFailed);
      return false;
    }
    if (!_live(launch)) {
      if (picked != null) await deleteQuietly(picked.path);
      return false;
    }
    state = state.copyWith(picking: false);
    if (picked == null) return false;
    final prepared = await _prepare(picked.path, launch);
    if (prepared == null) return false;
    return _upload(launch, prepared, shownVersion);
  }

  /// Sends the prepared photo again (it failed before). Returns true when the
  /// server saved it.
  ///
  /// [shownVersion] is the photo shown at this press: after a 409 the account
  /// was read again, so a retry replaces what the member sees now.
  Future<bool> upload({String? shownVersion}) {
    final photo = state.picked;
    if (photo == null || state.busy) return Future.value(false);
    return _upload(_launch(), photo, shownVersion);
  }

  /// Sends [photo], the very photo the caller made or meant: if it is no longer
  /// the pending photo (a newer press replaced it) nothing is sent and nothing
  /// of the newer press is touched.
  Future<bool> _upload(
    _Launch launch,
    PickedPhoto photo,
    String? shownVersion,
  ) async {
    if (!identical(state.picked, photo) || state.busy) return false;
    if (!_live(launch)) {
      await _release(photo.path);
      return false;
    }
    _uploadingPath = photo.path;
    state = state.copyWith(
      phase: ProfilePhotoPhase.uploading,
      clearFailure: true,
      progress: 0,
    );
    try {
      await ref
          .read(authRepositoryProvider)
          .uploadPhoto(
            filePath: photo.path,
            fileName: photo.fileName,
            contentType: photo.contentType,
            shownVersion: shownVersion,
            onProgress: (sent, total) {
              if (_live(launch) && total > 0) {
                state = state.copyWith(progress: sent / total);
              }
            },
          );
    } on ApiException catch (error) {
      _uploadingPath = null;
      final failure = ProfilePhotoFailure.of(error);
      if (failure == ProfilePhotoFailure.photoChanged && ref.mounted) {
        // The server's photo moved on: whatever this press does next, the
        // account's one owner shows what is really there (rule P-G).
        unawaited(ref.read(sessionProvider.notifier).refreshAccount());
        _refreshOwnPhotoReads();
      }
      if (!_live(launch)) {
        await _release(photo.path);
        return false;
      }
      if (!failure.canRetry) {
        // A file the server will never accept is not kept, and neither is
        // one a banned account cannot send.
        await _drop(photo);
        if (_live(launch)) _fail(failure);
      } else if (!await File(photo.path).exists()) {
        // The phone cleared the file between the pick and the stream: a
        // retry could only fail the same way.
        await _drop(photo);
        if (_live(launch)) _fail(ProfilePhotoFailure.unreadable);
      } else if (_live(launch)) {
        state = state.copyWith(
          phase: ProfilePhotoPhase.failed,
          failure: failure,
        );
      } else {
        await _release(photo.path);
      }
      return false;
    } on FileSystemException {
      // The phone cleared the file between the pick and the upload.
      _uploadingPath = null;
      if (!_live(launch)) {
        await _release(photo.path);
        return false;
      }
      await _drop(photo);
      if (_live(launch)) _fail(ProfilePhotoFailure.unreadable);
      return false;
    }
    _uploadingPath = null;
    if (!_live(launch)) {
      await _release(photo.path);
      return false;
    }
    await _drop(photo);
    if (!_live(launch)) return false;
    state = const ProfilePhotoState();
    unawaited(ref.read(sessionProvider.notifier).refreshAccount());
    _refreshOwnPhotoReads();
    return true;
  }

  /// The member gave up on the photo that is waiting. Refused while an
  /// operation is running: a Discard in the same frame as a retry would
  /// delete the file the upload is reading.
  Future<void> discard() async {
    if (state.busy) return;
    _epoch++;
    final photo = state.picked;
    if (!ref.mounted) return;
    // The photo is detached at once and its file goes on its own time: a press
    // made while it is being deleted starts from clean state and keeps it.
    state = const ProfilePhotoState();
    if (photo != null) await _release(photo.path);
  }

  /// Removes the photo, or dismisses the notice that Wassla removed it.
  ///
  /// [shownVersion] is the photo the member was looking at when they pressed.
  /// If another device has put a different one up since, nothing is removed:
  /// the profile is read again to show what is there and the answer is stale.
  Future<ProfilePhotoRemoval> remove({required String shownVersion}) async {
    if (state.busy) return const ProfilePhotoRemoval.stale();
    final launch = _launch();
    state = state.copyWith(removing: true);
    try {
      await ref
          .read(authRepositoryProvider)
          .removePhoto(shownVersion: shownVersion);
    } on ApiException catch (error) {
      if (_live(launch)) {
        state = state.copyWith(removing: false);
        if (error.code == ApiErrorCode.profilePhotoChanged) {
          unawaited(ref.read(sessionProvider.notifier).refreshAccount());
          _refreshOwnPhotoReads();
          return const ProfilePhotoRemoval.stale();
        }
        return ProfilePhotoRemoval.failed(error);
      }
      // A later press or discard owns the state now; a late answer to this
      // removal is not its to apply.
      return const ProfilePhotoRemoval.stale();
    }
    if (!_live(launch)) return const ProfilePhotoRemoval.stale();
    // Whatever went wrong with an earlier replacement is obsolete now.
    final pending = state.picked;
    if (pending != null) await _drop(pending);
    if (!_live(launch)) return const ProfilePhotoRemoval.stale();
    state = const ProfilePhotoState();
    unawaited(ref.read(sessionProvider.notifier).refreshAccount());
    _refreshOwnPhotoReads();
    return const ProfilePhotoRemoval.done();
  }

  /// Prepares [sourcePath] and keeps the result as the pending photo; a pick
  /// it replaces has its file deleted. Every wait on the file system is
  /// followed by a check that [launch] is still live, before anything is
  /// written.
  Future<PickedPhoto?> _prepare(String sourcePath, _Launch launch) async {
    state = state.copyWith(
      phase: ProfilePhotoPhase.uploading,
      clearFailure: true,
      progress: 0,
    );
    String? output;
    try {
      output = await ref.read(profilePhotoPreparerProvider)(sourcePath);
      _owned.add(output);
      if (!await _stillLive(launch, output)) return null;
      final type = sniffImageType(await readHead(output));
      if (!await _stillLive(launch, output)) return null;
      // The platform answered with something that is not an image: it did not
      // do its job, which is no verdict on the picture.
      if (type == null) throw const PhotoPrepareFailed();
      final length = await File(output).length();
      if (!await _stillLive(launch, output)) return null;
      if (length > _maxPhotoBytes) {
        await _release(output);
        if (_live(launch)) _fail(ProfilePhotoFailure.tooLarge);
        return null;
      }
      final photo = PickedPhoto(
        path: output,
        contentType: type,
        fileName: 'photo.${extensionFor(type)}',
      );
      final replaced = state.picked;
      state = state.copyWith(
        phase: ProfilePhotoPhase.idle,
        picked: photo,
        clearFailure: true,
      );
      if (replaced != null && replaced.path != photo.path) {
        await _release(replaced.path);
      }
      return photo;
    } on FileSystemException {
      if (output != null) await _release(output);
      _failPrepare(launch, ProfilePhotoFailure.unreadable);
    } on UnsupportedPhoto {
      if (output != null) await _release(output);
      _failPrepare(launch, ProfilePhotoFailure.unsupported);
    } on PhotoPrepareFailed {
      if (output != null) await _release(output);
      _failPrepare(launch, ProfilePhotoFailure.prepareFailed);
    }
    return null;
  }

  /// After a wait in [_prepare]: true while [launch] is live. Otherwise the
  /// prepared file at [output] goes, the flow starts over if nothing else will,
  /// and false is answered.
  Future<bool> _stillLive(_Launch launch, String output) async {
    if (_live(launch)) return true;
    await _release(output);
    return false;
  }

  void _failPrepare(_Launch launch, ProfilePhotoFailure failure) {
    if (_live(launch)) _fail(failure);
  }

  void _fail(ProfilePhotoFailure failure) {
    state = ProfilePhotoState(
      phase: ProfilePhotoPhase.failed,
      failure: failure,
      picked: state.picked,
    );
  }

  /// Deletes [photo]'s file and forgets it as the pending photo.
  Future<void> _drop(PickedPhoto photo) async {
    await _release(photo.path);
    if (ref.mounted && identical(state.picked, photo)) {
      state = state.copyWith(clearPicked: true);
    }
  }

  /// Deletes a prepared file this controller made.
  Future<void> _release(String path) async {
    _owned.remove(path);
    await deleteQuietly(path);
  }

  /// Every retained read that holds the member's own photo, so none keeps
  /// showing the old one: the own public profile (and its preview) and any
  /// person page, which may be the member's own.
  void _refreshOwnPhotoReads() {
    ref
      ..invalidate(ownProfileProvider)
      ..invalidate(personProvider);
  }
}
