/// The private proof for one product line whose category asks for one.
///
/// A proof is staged with [RequestRepository.stageProductProof] before the
/// request exists and only its server id is reported through [onChanged]; the
/// chosen file, its path and any preview never leave this widget. The parent
/// owns that id ([proofId]) so a saved draft restores the proof.
///
/// The server accepts JPEG, PNG and PDF up to 10 MiB and sniffs the bytes
/// itself; the local size check only saves a doomed upload. Every pick and
/// upload carries a generation, and the upload a [CancelToken] cancelled when
/// the widget goes away, the account changes or the parent's proof moves, so
/// a late answer can never attach to the wrong state or account.
library;

import 'dart:async';

import 'package:dio/dio.dart' show CancelToken;
import 'package:file_selector/file_selector.dart'
    show XFile, XTypeGroup, openFile;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart' show ImageSource;

import '../../core/api/api_exception.dart';
import '../../core/media/pick_blocked_message.dart';
import '../../core/media/pick_guard.dart';
import '../../core/session/session.dart';
import '../../data/repositories.dart';
import '../../design/components/primitives.dart';
import '../../design/components/status.dart';
import '../../design/tokens.dart';
import '../../l10n/app_localizations.dart';
import '../auth/email_gate.dart';

/// Shared resize and JPEG quality policy for request photos (item photo and
/// product-proof camera), keeping uploads well under the 20 MP server ceiling.
const itemPhotoMaxEdge = 2048.0;
const itemPhotoQuality = 88;

/// Opens the system file chooser for a product proof.
///
/// JPEG, PNG and PDF only: extensions for desktop, UTIs for iOS and MIME types
/// for Android. A test replaces this provider so no real chooser opens.
final productProofFilePickerProvider = Provider<Future<XFile?> Function()>(
  (ref) =>
      () => openFile(
        acceptedTypeGroups: const [
          XTypeGroup(
            extensions: ['jpg', 'jpeg', 'png', 'pdf'],
            uniformTypeIdentifiers: [
              'public.jpeg',
              'public.png',
              'com.adobe.pdf',
            ],
            mimeTypes: ['image/jpeg', 'image/png', 'application/pdf'],
          ),
        ],
      ),
);

sealed class _Failure {
  const _Failure();
}

final class _BlockedPick extends _Failure {
  const _BlockedPick(this.uncertain);

  final bool uncertain;
}

final class _PickFailed extends _Failure {
  const _PickFailed();
}

final class _TooLarge extends _Failure {
  const _TooLarge();
}

final class _UploadFailed extends _Failure {
  const _UploadFailed(this.error);

  final ApiException? error;
}

/// Picks, uploads and reports the private proof for one product line.
///
/// The prompt comes from the server, already localized by the caller. The
/// widget never shows a file name, path or preview; it shows only the staged
/// state and the server id the parent holds.
class ProductProof extends ConsumerStatefulWidget {
  const ProductProof({
    required this.prompt,
    required this.proofId,
    required this.onChanged,
    required this.enabled,
    this.onBeforePick,
    this.showRequiredError = false,
    super.key,
  });

  /// The localized proof prompt configured on the selected product node.
  final String prompt;

  /// The staged proof id the parent currently holds, or null.
  final int? proofId;

  /// Called with the new proof id once a proof is staged, or null when a
  /// replacement starts.
  final ValueChanged<int?> onChanged;

  /// When false, picking and uploading are read-only.
  final bool enabled;

  /// Called before opening the camera or file picker (e.g. to checkpoint the
  /// form draft). Returning false stops the pick before the picker opens.
  final Future<bool> Function()? onBeforePick;

  /// Shows the required-proof error when no proof is attached, uploading or
  /// failed.
  final bool showRequiredError;

  @override
  ConsumerState<ProductProof> createState() => _ProductProofState();
}

class _ProductProofState extends ConsumerState<ProductProof> {
  /// The largest product proof the server accepts (10 MiB).
  static const _maxBytes = 10 * 1024 * 1024;

  /// The account this widget was built for; an answer for another one is
  /// never attached.
  late final int? _accountId;

  /// Names the one pick or upload whose answer may still land.
  int _attempt = 0;

  CancelToken? _cancel;
  XFile? _file;
  bool _picking = false;
  bool _uploading = false;
  int? _stagedId;
  int? _clearingProofId;
  _Failure? _failure;

  @override
  void initState() {
    super.initState();
    _accountId = ref.read(accountProvider)?.id;
  }

  @override
  void didUpdateWidget(ProductProof oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.proofId == oldWidget.proofId &&
        widget.prompt == oldWidget.prompt) {
      return;
    }
    if (widget.prompt == oldWidget.prompt &&
        widget.proofId == null &&
        _clearingProofId != null &&
        oldWidget.proofId == _clearingProofId) {
      _clearingProofId = null;
      _stagedId = null;
      return;
    }
    // The parent's truth moved (a saved draft arrived, the prompt changed, or
    // the proof was replaced or cleared): drop the local echo and any work for
    // the old one, including an upload for a prompt that no longer exists.
    _stagedId = null;
    _forget();
  }

  @override
  void dispose() {
    _attempt++;
    _cancel?.cancel();
    _cancel = null;
    super.dispose();
  }

  /// Cancels whatever is in flight and forgets its result without touching
  /// any file or the parent.
  void _forget() {
    _attempt++;
    _cancel?.cancel();
    _cancel = null;
    _file = null;
    _picking = false;
    _uploading = false;
    _clearingProofId = null;
    _failure = null;
  }

  bool get _free => widget.enabled && !_picking && !_uploading;

  /// True while [attempt] is the live one and the same account is signed in.
  /// An account change during an await forgets the work first.
  bool _stillLive(int attempt) {
    if (!mounted || attempt != _attempt) return false;
    if (ref.read(accountProvider)?.id == _accountId) return true;
    _onAccountChanged();
    return false;
  }

  void _onAccountChanged() {
    if (!mounted) return;
    setState(() {
      _stagedId = null;
      _forget();
    });
  }

  Future<void> _pickFile() => _pick(camera: false);

  Future<void> _pickCamera() => _pick(camera: true);

  Future<void> _pick({required bool camera}) async {
    if (!_free) return;
    final attempt = ++_attempt;
    setState(() {
      _picking = true;
      _failure = null;
    });

    final beforePick = widget.onBeforePick;
    if (beforePick != null) {
      final saved = await beforePick();
      if (!_stillLive(attempt)) return;
      if (!saved || !widget.enabled) {
        setState(() => _picking = false);
        return;
      }
    }

    XFile? picked;
    try {
      picked = camera
          ? await ref
                .read(pickGuardProvider)
                .pickImage(
                  PickPurpose.productProof,
                  source: ImageSource.camera,
                  maxWidth: itemPhotoMaxEdge,
                  maxHeight: itemPhotoMaxEdge,
                  imageQuality: itemPhotoQuality,
                )
          : await ref.read(productProofFilePickerProvider)();
    } on PickBlockedException catch (error) {
      if (!_stillLive(attempt)) return;
      setState(() {
        _picking = false;
        _failure = _BlockedPick(error.uncertain);
      });
      return;
    } on Exception {
      if (!_stillLive(attempt)) return;
      setState(() {
        _picking = false;
        _failure = const _PickFailed();
      });
      return;
    }
    if (!_stillLive(attempt)) return;
    if (picked == null) {
      setState(() => _picking = false);
      return;
    }

    try {
      final size = await picked.length();
      if (!_stillLive(attempt)) return;
      if (size > _maxBytes) {
        setState(() {
          _picking = false;
          _failure = const _TooLarge();
        });
        return;
      }
    } on Exception {
      if (!_stillLive(attempt)) return;
      setState(() {
        _picking = false;
        _failure = const _PickFailed();
      });
      return;
    }
    if (!mounted || !widget.enabled) {
      if (mounted) setState(() => _picking = false);
      return;
    }
    await _upload(picked);
  }

  Future<void> _retry() async {
    final file = _file;
    if (file == null || !_free) return;
    await _upload(file);
  }

  Future<void> _upload(XFile file) async {
    if (!mounted || !widget.enabled || _uploading) return;
    final attempt = ++_attempt;
    final token = CancelToken();
    _cancel = token;
    final clearing = widget.proofId;
    if (clearing != null) _clearingProofId = clearing;
    setState(() {
      _file = file;
      _picking = false;
      _uploading = true;
      _stagedId = null;
      _failure = null;
    });
    if (clearing != null) widget.onChanged(null);

    try {
      final id = await ref
          .read(requestRepositoryProvider)
          .stageProductProof(file: file, cancelToken: token);
      if (!_stillLive(attempt) || token.isCancelled) return;
      if (!widget.enabled) {
        // The parent locked the form while the file was uploading: never
        // attach a proof it no longer accepts.
        setState(() {
          _uploading = false;
          _file = null;
          _cancel = null;
        });
        return;
      }
      setState(() {
        _uploading = false;
        _file = null;
        _cancel = null;
        _stagedId = id;
      });
      widget.onChanged(id);
    } on ApiException catch (error) {
      if (!_stillLive(attempt) || token.isCancelled) return;
      if (error.kind == ApiFailureKind.cancelled) {
        setState(() {
          _uploading = false;
          _file = null;
          _cancel = null;
        });
        return;
      }
      if (isEmailVerificationRequired(error)) {
        setState(() {
          _uploading = false;
          _cancel = null;
        });
        if (!mounted) return;
        unawaited(
          handleEmailVerificationRequired(context, error, onConfirmed: _retry),
        );
        return;
      }
      setState(() {
        _uploading = false;
        _cancel = null;
        _failure = _UploadFailed(error);
      });
    } on Exception {
      if (!_stillLive(attempt) || token.isCancelled) return;
      setState(() {
        _uploading = false;
        _cancel = null;
        _failure = const _UploadFailed(null);
      });
    }
  }

  Widget _failureNotice(L l, _Failure failure, bool canAct) {
    switch (failure) {
      case _BlockedPick(:final uncertain):
        return InfoNotice(
          message: l.pickBlocked(PickBlockedException(uncertain: uncertain)),
          tone: StatusTone.bad,
          icon: Icons.error_outline_rounded,
        );
      case _PickFailed():
        return InfoNotice(
          message: l.parcelProofPickFailed,
          tone: StatusTone.bad,
          icon: Icons.error_outline_rounded,
        );
      case _TooLarge():
        return InfoNotice(
          message: l.parcelProofTooLarge,
          tone: StatusTone.bad,
          icon: Icons.error_outline_rounded,
        );
      case _UploadFailed(:final error):
        final message = switch (error?.code.raw) {
          'proof_file_too_large' => l.parcelProofTooLarge,
          'proof_type_unsupported' ||
          'proof_invalid' => l.parcelProofTypeNotAllowed,
          'proof_multiple_files' => l.parcelProofOneFile,
          'proof_file_missing' => l.parcelProofRequired,
          'proof_storage_unavailable' => l.proofErrorStorageUnavailable,
          _ => switch (error?.statusCode) {
            413 => l.parcelProofTooLarge,
            415 => l.parcelProofTypeNotAllowed,
            _ => l.parcelProofUploadFailed,
          },
        };
        final retryable = error == null || error.isRetryable;
        final canRetry = retryable && canAct && _file != null;
        return InfoNotice(
          message: message,
          tone: retryable ? StatusTone.waiting : StatusTone.bad,
          icon: retryable ? Icons.refresh_rounded : Icons.error_outline_rounded,
          actionLabel: canRetry ? l.actionRetry : null,
          onAction: canRetry ? _retry : null,
        );
    }
  }

  @override
  Widget build(BuildContext context) {
    ref.listen<int?>(accountProvider.select((account) => account?.id), (
      previous,
      next,
    ) {
      if (previous != next) _onAccountChanged();
    });
    final l = L.of(context);
    final c = context.colors;
    final text = Theme.of(context).textTheme;
    final hasProof = widget.proofId != null || _stagedId != null;
    final canAct = widget.enabled && !_picking && !_uploading;
    final failure = _failure;

    return Container(
      decoration: BoxDecoration(
        color: c.surfaceSunken,
        borderRadius: AppRadius.rMd,
        border: Border.all(color: c.hairline),
      ),
      padding: const EdgeInsets.all(AppSpace.md),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              ExcludeSemantics(
                child: Container(
                  width: 36,
                  height: 36,
                  decoration: BoxDecoration(
                    color: c.brandSoft,
                    borderRadius: AppRadius.rSm,
                  ),
                  alignment: Alignment.center,
                  child: Icon(
                    Icons.fact_check_outlined,
                    size: AppIconSize.medium,
                    color: c.brandInk,
                  ),
                ),
              ),
              const SizedBox(width: AppSpace.sm),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(widget.prompt, style: text.titleSmall),
                    const SizedBox(height: AppSpace.xs),
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        ExcludeSemantics(
                          child: Icon(
                            Icons.lock_outline_rounded,
                            size: AppIconSize.small,
                            color: c.textTertiary,
                          ),
                        ),
                        const SizedBox(width: AppSpace.xs),
                        Expanded(
                          child: Text(
                            l.parcelProofPrivacy,
                            style: text.bodySmall?.copyWith(
                              color: c.textSecondary,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: AppSpace.sm),
          Text(
            l.parcelProofFormatRule,
            style: text.bodySmall?.copyWith(color: c.textTertiary),
          ),
          if (hasProof && !_uploading) ...[
            const SizedBox(height: AppSpace.md),
            Semantics(
              liveRegion: true,
              child: Row(
                children: [
                  ExcludeSemantics(
                    child: Icon(
                      Icons.check_circle_rounded,
                      size: AppIconSize.medium,
                      color: c.success,
                    ),
                  ),
                  const SizedBox(width: AppSpace.xs),
                  Expanded(
                    child: Text(
                      l.parcelProofReady,
                      style: text.bodyMedium?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
          if (_uploading) ...[
            const SizedBox(height: AppSpace.md),
            Semantics(
              liveRegion: true,
              label: l.parcelProofUploading,
              excludeSemantics: true,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    l.parcelProofUploading,
                    style: text.bodySmall?.copyWith(color: c.textSecondary),
                  ),
                  const SizedBox(height: AppSpace.xs),
                  const LinearProgressIndicator(),
                ],
              ),
            ),
          ],
          if (!_uploading && failure != null) ...[
            const SizedBox(height: AppSpace.md),
            _failureNotice(l, failure, canAct),
          ] else if (!_uploading && !hasProof && widget.showRequiredError) ...[
            const SizedBox(height: AppSpace.sm),
            Semantics(
              liveRegion: true,
              child: Text(
                l.parcelProofRequired,
                style: text.bodySmall?.copyWith(color: c.danger),
              ),
            ),
          ],
          const SizedBox(height: AppSpace.md),
          AppActionPair(
            first: AppButton(
              label: hasProof ? l.parcelProofReplace : l.parcelProofChooseFile,
              icon: hasProof
                  ? Icons.swap_horiz_rounded
                  : Icons.attach_file_rounded,
              variant: AppButtonVariant.secondary,
              onPressed: canAct ? _pickFile : null,
            ),
            second: AppButton(
              label: l.parcelProofTakePhoto,
              icon: Icons.photo_camera_outlined,
              variant: AppButtonVariant.secondary,
              onPressed: canAct ? _pickCamera : null,
            ),
          ),
        ],
      ),
    );
  }
}
