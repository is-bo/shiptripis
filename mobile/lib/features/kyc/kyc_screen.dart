/// Identity verification.
///
/// KYC is the one surface that does not talk to the main API. It posts
/// multipart to a separate Go service through the gateway, with its own
/// limits and its own `{"error": "..."}` envelope, which `ApiException`
/// already normalises.
///
/// Three consequences the screen handles explicitly:
///
/// * **The idempotency key is generated once and kept.** It is what makes a
///   retry a no-op rather than a second review sitting in a queue. Regenerating
///   it on every tap would defeat the mechanism entirely, so it lives in state
///   and survives a failure.
///
/// * **There is no status endpoint.** After a successful submission the app
///   re-reads the account, whose `is_kyc_verified` is the authoritative gate
///   and whose `kyc_status` is display-only.
///
/// * **`unverified` is ambiguous** — it covers "never submitted" and "expired,
///   resubmit". The copy therefore says what to do next instead of asserting
///   which of the two happened.
library;

import 'dart:io';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart'
    show CameraDevice, ImageSource, XFile;

import '../../core/api/api_exception.dart';
import '../../core/media/pick_guard.dart';
import '../../core/media/pick_blocked_message.dart';
import '../../core/session/session.dart';
import '../../data/repositories.dart';
import '../../design/components/feedback.dart';
import '../../design/components/navigation.dart';
import '../../design/components/primitives.dart';
import '../../design/components/status.dart';
import '../../design/layout/app_scaffold.dart';
import '../../design/tokens.dart';
import '../../domain/account.dart';
import '../../domain/kyc.dart';
import '../../l10n/app_localizations.dart';

class KycScreen extends ConsumerStatefulWidget {
  const KycScreen({super.key});

  @override
  ConsumerState<KycScreen> createState() => _KycScreenState();
}

class _KycScreenState extends ConsumerState<KycScreen> {
  /// Generated once for the whole screen. Retrying a failed submission reuses
  /// it, which is exactly what the server's `ON CONFLICT DO NOTHING` expects.
  late final String _idempotencyKey = _newIdempotencyKey();

  KycDocumentType _documentType = KycDocumentType.idCard;
  final Map<_Photo, XFile> _photos = {};

  /// The photo the member pressed to take again; null follows the order.
  _Photo? _chosen;

  bool _busy = false;
  double _progress = 0;
  String? _fileError;

  static String _newIdempotencyKey() {
    // 32 lowercase hex characters, which is the format the Go service
    // validates. `Random.secure` because it is a de-duplication token that
    // must not collide across users.
    final random = Random.secure();
    final buffer = StringBuffer();
    for (var i = 0; i < 32; i++) {
      buffer.write(random.nextInt(16).toRadixString(16));
    }
    return buffer.toString();
  }

  Future<void> _pick(_Photo photo, ImageSource source) async {
    final l = L.of(context);
    final session = ref.read(accountSessionProvider);
    if (session == null) return;

    final XFile file;
    final int length;
    try {
      final picked = await ref
          .read(pickGuardProvider)
          .pickImage(
            PickPurpose.identityDocument,
            source: source,
            preferredCameraDevice: photo == _Photo.face
                ? CameraDevice.front
                : CameraDevice.rear,
            maxWidth: KycLimits.maxImageSide,
            maxHeight: KycLimits.maxImageSide,
            imageQuality: 92,
          );
      if (picked == null ||
          !mounted ||
          ref.read(accountSessionProvider) != session) {
        return;
      }
      file = picked;
      length = await file.length();
    } on Object catch (error) {
      if (mounted && ref.read(accountSessionProvider) == session) {
        AppSnack.failure(
          context,
          null,
          fallback: switch (error) {
            PickBlockedException() => l.pickBlocked(error),
            FileSystemException() => l.profilePhotoUnreadable,
            _ => l.profilePhotoPickFailed,
          },
        );
      }
      return;
    }
    if (!mounted || ref.read(accountSessionProvider) != session) return;
    if (length > KycLimits.maxImageBytes) {
      setState(() => _fileError = l.kycFileTooLarge);
      return;
    }
    final mime = file.mimeType ?? _mimeFromPath(file.path);
    if (!KycLimits.allowedContentTypes.contains(mime)) {
      setState(() => _fileError = l.kycFileTypeNotAllowed);
      return;
    }

    setState(() {
      _fileError = null;
      _photos[photo] = file;
      _chosen = null;
    });
  }

  static String _mimeFromPath(String path) {
    final lower = path.toLowerCase();
    if (lower.endsWith('.png')) return 'image/png';
    if (lower.endsWith('.jpg') || lower.endsWith('.jpeg')) return 'image/jpeg';
    return '';
  }

  List<_Photo> get _needed => [
    _Photo.front,
    if (_documentType.requiresBackImage) _Photo.back,
    _Photo.face,
  ];

  /// The photo to take now: the one pressed, else the first still missing.
  _Photo? get _current =>
      _chosen ?? _needed.where((p) => !_photos.containsKey(p)).firstOrNull;

  /// Another document needs its own photos; the face stays the same.
  void _useDocument(KycDocumentType type) => setState(() {
    _documentType = type;
    _photos
      ..remove(_Photo.front)
      ..remove(_Photo.back);
    _chosen = null;
  });

  Future<void> _submit() async {
    final front = _photos[_Photo.front];
    final back = _photos[_Photo.back];
    final face = _photos[_Photo.face];
    if (front == null || face == null) return;
    final l = L.of(context);
    setState(() {
      _busy = true;
      _progress = 0;
    });

    try {
      await ref
          .read(kycRepositoryProvider)
          .submit(
            documentType: _documentType,
            idempotencyKey: _idempotencyKey,
            front: (path: front.path, name: front.name),
            selfie: (path: face.path, name: face.name),
            back: _documentType.requiresBackImage && back != null
                ? (path: back.path, name: back.name)
                : null,
            onProgress: (sent, total) {
              if (mounted && total > 0) {
                setState(() => _progress = sent / total);
              }
            },
          );

      // No KYC status endpoint exists: the account is where status lives.
      await ref.read(sessionProvider.notifier).refreshAccount();
      if (!mounted) return;
      AppSnack.success(context, l.kycSubmitted);
    } on ApiException catch (error) {
      if (!mounted) return;
      AppSnack.failure(
        context,
        error,
        fallback: error.kind == ApiFailureKind.server ? l.kycUnavailable : null,
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = L.of(context);
    final account = ref.watch(accountProvider);
    final status = account?.kycStatus ?? KycStatus.unknown;

    // Verified or awaiting review: there is nothing for the user to do, so the
    // screen states the position rather than showing an inert form.
    if (status == KycStatus.verified || status == KycStatus.pending) {
      final done = status == KycStatus.verified;
      return AppScaffold(
        topBar: AppTopBar(title: l.kycTitle, showBack: true, showTitle: false),
        body: ListView(
          padding: AppScrollPadding.page(context),
          children: [
            AppEmptyState(
              title: done ? l.kycApprovedTitle : l.kycPendingTitle,
              body: done ? l.kycApprovedBody : l.kycPendingBody,
              icon: done ? Icons.verified_outlined : Icons.schedule_rounded,
            ),
          ],
        ),
      );
    }

    final text = Theme.of(context).textTheme;
    final reason = account?.kycRejectionReason ?? '';
    final current = _current;
    final missing = _needed.where((p) => !_photos.containsKey(p)).length;

    return AppScaffold(
      topBar: AppTopBar(
        title: l.kycPhotosLeft(missing),
        subtitle: l.kycWhyShort,
        showBack: true,
      ),
      body: ListView(
        padding: AppScrollPadding.pageWithFooter(context),
        children: [
          if (status == KycStatus.rejected) ...[
            InfoNotice(
              title: l.kycRejectedTitle,
              message: [
                l.kycRejectedBody,
                if (reason.isNotEmpty) l.proofRejectedReason(reason),
              ].join('\n'),
              tone: StatusTone.bad,
              icon: Icons.error_outline_rounded,
            ),
            const SizedBox(height: AppSpace.lg),
          ],
          if (_fileError != null) ...[
            InfoNotice(
              message: _fileError!,
              tone: StatusTone.bad,
              icon: Icons.error_outline_rounded,
            ),
            const SizedBox(height: AppSpace.lg),
          ],
          for (final photo in _needed) ...[
            _PhotoCard(
              key: ValueKey('kyc-${photo.name}'),
              label: photo.label(l, _documentType),
              icon: photo.icon,
              taken: _photos.containsKey(photo),
              current: photo == current,
              onTap: _busy ? null : () => setState(() => _chosen = photo),
            ),
            const SizedBox(height: AppSpace.md),
          ],
          if (current == _Photo.face)
            HintLine(text: l.kycSelfieHelp)
          else
            for (final (type, label) in [
              (KycDocumentType.idCard, l.kycUseIdCard),
              (KycDocumentType.passport, l.kycUsePassport),
              (KycDocumentType.drivingLicense, l.kycUseLicence),
            ])
              if (type != _documentType)
                AppButton(
                  label: label,
                  variant: AppButtonVariant.tertiary,
                  onPressed: _busy ? null : () => _useDocument(type),
                ),
          if (_busy) ...[
            const SizedBox(height: AppSpace.lg),
            Semantics(
              liveRegion: true,
              label: l.kycUploading,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  LinearProgressIndicator(
                    value: _progress == 0 ? null : _progress,
                  ),
                  const SizedBox(height: AppSpace.sm),
                  ExcludeSemantics(
                    child: Text(l.kycUploading, style: text.bodyMedium),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
      footer: current == null
          ? AppButton(
              label: l.kycSubmitAction,
              isLoading: _busy,
              onPressed: _submit,
            )
          : Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                AppButton(
                  label: current.takeLabel(l, _documentType),
                  icon: Icons.photo_camera_outlined,
                  onPressed: () => _pick(current, ImageSource.camera),
                ),
                // The face is always taken now, never picked from the library.
                if (current != _Photo.face)
                  AppButton(
                    label: l.photoFromLibrary,
                    variant: AppButtonVariant.tertiary,
                    onPressed: () => _pick(current, ImageSource.gallery),
                  ),
              ],
            ),
    );
  }
}

/// The photos of a check, in the order they are asked for.
enum _Photo {
  front(Icons.badge_outlined),
  back(Icons.credit_card_outlined),
  face(Icons.account_circle_outlined);

  const _Photo(this.icon);

  final IconData icon;

  String label(L l, KycDocumentType type) => switch ((this, type)) {
    (face, _) => l.kycSlotFace,
    (_, KycDocumentType.passport) => l.kycSlotPassport,
    (front, KycDocumentType.idCard) => l.kycSlotIdFront,
    (back, KycDocumentType.idCard) => l.kycSlotIdBack,
    (front, KycDocumentType.drivingLicense) => l.kycSlotLicenceFront,
    (back, KycDocumentType.drivingLicense) => l.kycSlotLicenceBack,
  };

  String takeLabel(L l, KycDocumentType type) => switch ((this, type)) {
    (face, _) => l.kycTakeFace,
    (_, KycDocumentType.passport) => l.kycTakePassport,
    (front, _) => l.kycTakeFront,
    (back, _) => l.kycTakeBack,
  };
}

/// One photo of the check: taken, the one to take now, or still to come.
class _PhotoCard extends StatelessWidget {
  const _PhotoCard({
    required this.label,
    required this.icon,
    required this.taken,
    required this.current,
    required this.onTap,
    super.key,
  });

  final String label;
  final IconData icon;
  final bool taken;
  final bool current;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final l = L.of(context);
    final c = context.colors;
    return DecoratedBox(
      position: DecorationPosition.foreground,
      decoration: BoxDecoration(
        borderRadius: AppRadius.card,
        border: current ? Border.all(color: c.brandInk, width: 2) : null,
      ),
      child: AppRowCard(
        children: [
          AppRow(
            leading: Icon(
              icon,
              size: AppIconSize.large,
              color: taken || current ? c.textPrimary : c.textSecondary,
            ),
            title: label,
            subtitle: current
                ? l.kycSlotNow
                : taken
                ? l.kycSlotDone
                : l.kycSlotNext,
            subtitleColor: taken && !current ? c.success : null,
            trailing: taken
                ? Icon(Icons.check_circle_rounded, color: c.success)
                : const SizedBox.shrink(),
            onTap: onTap,
          ),
        ],
      ),
    );
  }
}
