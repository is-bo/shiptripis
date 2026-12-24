/// Refusing a parcel at pickup (traveler).
///
/// The refusal is a statement recorded beside the deal; it never cancels the
/// deal or moves money by itself. After the report succeeds, a failed photo
/// upload is retried alone without re-posting the report.
library;

import 'dart:io' show File;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart' show CameraDevice, ImageSource;

import '../../app/app_state.dart';
import '../../core/api/api_exception.dart';
import '../../core/media/photo_prepare.dart' show readHead, sniffImageType;
import '../../core/media/pick_blocked_message.dart';
import '../../core/media/pick_guard.dart';
import '../../core/session/session.dart';
import '../../data/repositories.dart';
import '../../design/components/feedback.dart';
import '../../design/components/forms.dart';
import '../../design/components/images.dart';
import '../../design/components/navigation.dart';
import '../../design/components/primitives.dart';
import '../../design/components/status.dart';
import '../../design/layout/app_scaffold.dart';
import '../../design/tokens.dart';
import '../../domain/problems.dart';
import '../../l10n/app_localizations.dart';
import '../problems/problem_widgets.dart';
import 'deal_parts.dart';
import 'parcel_refused_screen.dart';

export 'parcel_refused_screen.dart';

const _maxPhotoBytes = 10 * 1024 * 1024;
const _cameraMaxDimension = 1600.0;
const _cameraQuality = 85;
const _refusePhotoSize = 104.0;

typedef _RefusalPhoto = ({String path, String? name});

String refusalReasonLabel(L l, RefusalReason reason) => switch (reason) {
  RefusalReason.anotherItem => l.refusalReasonAnotherItem,
  RefusalReason.tooBig => l.refusalReasonTooBig,
  RefusalReason.forbidden => l.refusalReasonForbidden,
  RefusalReason.cannotInspect => l.refusalReasonCannotInspect,
  RefusalReason.other => l.refusalReasonOther,
};

class _RefuseFormModel extends ChangeNotifier {
  RefusalReason? reason;
  ShipmentProblem? saved;
  bool busy = false;
  String? error;

  void setReason(RefusalReason value) {
    reason = value;
    error = null;
    notifyListeners();
  }

  void setSaved(ShipmentProblem report) {
    saved = report;
    notifyListeners();
  }

  void setBusy(bool value) {
    busy = value;
    notifyListeners();
  }

  void setError(String? value) {
    error = value;
    notifyListeners();
  }
}

class RefuseParcelScreen extends ConsumerStatefulWidget {
  const RefuseParcelScreen({required this.dealId, super.key});

  final int dealId;

  @override
  ConsumerState<RefuseParcelScreen> createState() => _RefuseParcelScreenState();
}

class _RefuseParcelScreenState extends ConsumerState<RefuseParcelScreen> {
  final _photo = ValueNotifier<_RefusalPhoto?>(null);
  final _form = _RefuseFormModel();
  final _note = TextEditingController();
  late final AccountSession? _session;

  bool get _sameSession =>
      _session != null && ref.read(accountSessionProvider) == _session;

  @override
  void initState() {
    super.initState();
    _session = ref.read(accountSessionProvider);
  }

  @override
  void dispose() {
    _photo.dispose();
    _form.dispose();
    _note.dispose();
    super.dispose();
  }

  String? _missingReason(L l) {
    if (_form.saved != null) {
      return _photo.value == null ? l.takeDifferentMissingPhoto : null;
    }
    if (_form.reason == null) return l.refuseParcelPickReason;
    if (_form.reason == RefusalReason.other && _note.text.trim().isEmpty) {
      return l.refuseParcelOtherNeedsNote;
    }
    return null;
  }

  Future<void> _takePhoto() async {
    if (_form.busy || !mounted || !_sameSession) return;
    final l = L.of(context);
    _form.setError(null);
    try {
      final picked = await ref
          .read(pickGuardProvider)
          .pickImage(
            PickPurpose.problemPhoto,
            source: ImageSource.camera,
            maxWidth: _cameraMaxDimension,
            maxHeight: _cameraMaxDimension,
            imageQuality: _cameraQuality,
            preferredCameraDevice: CameraDevice.rear,
          );
      if (picked == null || !mounted || !_sameSession) return;
      if (await picked.length() > _maxPhotoBytes) {
        if (mounted && _sameSession) {
          _form.setError(l.takeDifferentErrorPhotoTooLarge);
        }
        return;
      }
      final type = sniffImageType(await readHead(picked.path));
      if (type != 'image/jpeg' && type != 'image/png') {
        if (mounted && _sameSession) _form.setError(l.problemPhotoInvalid);
        return;
      }
      if (!mounted || !_sameSession) return;
      _photo.value = (path: picked.path, name: picked.name);
    } on PickBlockedException catch (error) {
      if (mounted && _sameSession) _form.setError(l.pickBlocked(error));
    } on Exception {
      if (mounted && _sameSession) _form.setError(l.profilePhotoPickFailed);
    }
  }

  Future<void> _send() async {
    final l = L.of(context);
    if (_form.busy || !mounted || !_sameSession || _missingReason(l) != null) {
      return;
    }
    final dealId = widget.dealId;
    final repo = ref.read(problemRepositoryProvider);
    final photo = _photo.value;

    _form
      ..error = null
      ..setBusy(true);
    try {
      // The report and its private photo are two receipts: after the report
      // succeeds, a failed upload is retried alone without re-posting it.
      if (_form.saved == null) {
        final report = await repo.report(
          dealId: dealId,
          kind: ProblemKind.pickupRefused,
          refusalReason: _form.reason!,
          note: _note.text,
        );
        if (!mounted || !_sameSession) return;
        ref
          ..invalidate(dealProblemsProvider(dealId))
          ..invalidate(dealDetailProvider(dealId))
          ..invalidate(dealCancellationQuoteProvider(dealId))
          ..invalidate(unreadNotificationsProvider)
          ..invalidate(unreadActiveNotificationsProvider);
        if (report == null ||
            report.kind != ProblemKind.pickupRefused ||
            !report.reportedByMe ||
            report.id <= 0) {
          _form.setError(l.problemErrorNotAllowed);
          return;
        }
        _form.setSaved(report);
      }
      if (photo != null) {
        await repo.addPhotoFile(
          dealId: dealId,
          problemId: _form.saved!.id,
          filePath: photo.path,
          fileName: photo.name,
        );
        if (!mounted || !_sameSession) return;
        ref.invalidate(dealProblemsProvider(dealId));
      }
      if (!mounted) return;
      _openRefusedScreen();
    } on ApiException catch (error) {
      if (!mounted || !_sameSession) return;
      ref.invalidate(dealProblemsProvider(dealId));
      if (_form.saved != null) {
        switch (error.code.raw) {
          case 'problem_photo_invalid' || 'problem_photo_too_large':
            _photo.value = null;
            _form.setError(
              error.code.raw == 'problem_photo_too_large'
                  ? l.takeDifferentErrorPhotoTooLarge
                  : l.problemPhotoInvalid,
            );
          case 'problem_photo_already_attached' ||
              'problem_already_closed' ||
              'problem_photo_not_allowed':
            AppSnack.info(context, l.problemPhotoClosed);
            _openRefusedScreen();
          default:
            _form.setError(l.problemPhotoPartial);
        }
      } else {
        _form.setError(
          problemFailureMessage(l, error) ??
              describeFailure(context, error).body,
        );
      }
    } finally {
      if (mounted) _form.setBusy(false);
    }
  }

  void _openRefusedScreen() {
    Navigator.of(context).pushReplacement(
      MaterialPageRoute<void>(
        builder: (_) => ParcelRefusedScreen(dealId: widget.dealId),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l = L.of(context);
    final deal = ref.watch(dealDetailProvider(widget.dealId)).value;
    if (deal == null) {
      return AppScaffold(
        topBar: AppTopBar(title: l.refuseParcelTitle, showBack: true),
        body: DealGate(
          dealId: widget.dealId,
          builder: (_, _, _) => const SkeletonDetail(),
        ),
      );
    }
    final name = otherPerson(l, deal, isSender: false);
    final text = Theme.of(context).textTheme;
    final c = context.colors;

    return DismissKeyboardOnTap(
      child: AppScaffold(
        topBar: AppTopBar(
          title: l.refuseParcelTitle,
          subtitle: l.refuseParcelSubtitle(name),
          showBack: true,
          actions: [DeliveryHelpLink(deal: deal)],
        ),
        footer: ListenableBuilder(
          listenable: Listenable.merge([_form, _photo, _note]),
          builder: (context, _) {
            final missing = _missingReason(l);
            final retryPhotoOnly = _form.saved != null;
            return Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (missing != null) ...[
                  Text(
                    missing,
                    textAlign: TextAlign.center,
                    style: text.bodySmall?.copyWith(color: c.textSecondary),
                  ),
                  const SizedBox(height: AppSpace.sm),
                ],
                AppButton(
                  label: retryPhotoOnly
                      ? l.problemSendPhoto
                      : l.refuseParcelTitle,
                  isLoading: _form.busy,
                  onPressed: missing == null ? _send : null,
                ),
                if (retryPhotoOnly) ...[
                  const SizedBox(height: AppSpace.xs),
                  AppButton(
                    label: l.refuseParcelContinueWithoutPhoto,
                    variant: AppButtonVariant.secondary,
                    onPressed: _form.busy ? null : _openRefusedScreen,
                  ),
                ],
              ],
            );
          },
        ),
        body: ListView(
          padding: AppScrollPadding.pageWithFooter(context, top: AppSpace.xs),
          children: [
            ListenableBuilder(
              listenable: _form,
              builder: (context, _) {
                final locked = _form.busy || _form.saved != null;
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(l.refuseParcelWhy, style: text.titleSmall),
                    const SizedBox(height: AppSpace.sm),
                    Wrap(
                      spacing: AppSpace.sm,
                      runSpacing: AppSpace.sm,
                      children: [
                        for (final reason in RefusalReason.values)
                          ChoiceChip(
                            label: Text(refusalReasonLabel(l, reason)),
                            selected: _form.reason == reason,
                            onSelected: locked
                                ? null
                                : (_) => _form.setReason(reason),
                          ),
                      ],
                    ),
                  ],
                );
              },
            ),
            const SizedBox(height: AppSpace.lg),
            Text(l.refuseParcelPhotoLabel, style: text.titleSmall),
            const SizedBox(height: AppSpace.sm),
            // Photo tile rebuilds only when the picked photo changes, not while typing.
            ValueListenableBuilder<_RefusalPhoto?>(
              valueListenable: _photo,
              builder: (context, picked, _) => Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      _RefusePhotoTile(photo: picked, onTap: _takePhoto),
                      const SizedBox(width: AppSpace.md),
                      Expanded(
                        child: Text(
                          l.refuseParcelPhotoCaption,
                          style: text.bodySmall?.copyWith(
                            color: c.textSecondary,
                          ),
                        ),
                      ),
                    ],
                  ),
                  if (picked == null) ...[
                    const SizedBox(height: AppSpace.sm),
                    HintLine(
                      text: l.refuseParcelNoPhotoNote,
                      icon: Icons.info_outline_rounded,
                      color: c.attention,
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(height: AppSpace.lg),
            ListenableBuilder(
              listenable: _form,
              builder: (context, _) {
                final otherSelected = _form.reason == RefusalReason.other;
                final locked = _form.busy || _form.saved != null;
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    AppTextField(
                      label: otherSelected
                          ? l.refuseParcelNoteRequired
                          : l.refuseParcelNoteOptional,
                      hint: l.refuseParcelNoteHint(name),
                      controller: _note,
                      isRequired: otherSelected,
                      minLines: 2,
                      maxLines: 4,
                      maxLength: 1000,
                      enabled: !locked,
                      textInputAction: TextInputAction.newline,
                      keyboardType: TextInputType.multiline,
                      textCapitalization: TextCapitalization.sentences,
                    ),
                    if (_form.error != null) ...[
                      const SizedBox(height: AppSpace.sm),
                      Semantics(
                        liveRegion: true,
                        child: InfoNotice(
                          message: _form.error!,
                          tone: StatusTone.bad,
                          icon: Icons.error_outline_rounded,
                        ),
                      ),
                    ],
                  ],
                );
              },
            ),
          ],
        ),
      ),
    );
  }
}

class _RefusePhotoTile extends StatelessWidget {
  const _RefusePhotoTile({required this.photo, required this.onTap});

  final _RefusalPhoto? photo;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final l = L.of(context);
    final c = context.colors;
    final current = photo;

    return Semantics(
      button: true,
      label: current == null
          ? l.takeDifferentTakePhoto
          : l.takeDifferentRetakePhoto,
      onTap: onTap,
      child: ExcludeSemantics(
        child: SizedBox(
          width: _refusePhotoSize,
          height: _refusePhotoSize,
          child: Material(
            color: c.surfaceSunken,
            borderRadius: AppRadius.rMd,
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: onTap,
              borderRadius: AppRadius.rMd,
              child: current == null
                  ? DecoratedBox(
                      decoration: BoxDecoration(
                        borderRadius: AppRadius.rMd,
                        border: Border.all(color: c.hairlineStrong),
                      ),
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Icon(
                            Icons.photo_camera_outlined,
                            color: c.brandInk,
                            size: AppIconSize.large,
                          ),
                          const SizedBox(height: AppSpace.xs),
                          Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: AppSpace.xs,
                            ),
                            child: Text(
                              l.takeDifferentTakePhoto,
                              textAlign: TextAlign.center,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: Theme.of(context).textTheme.labelSmall,
                            ),
                          ),
                        ],
                      ),
                    )
                  : Image.file(
                      File(current.path),
                      fit: BoxFit.cover,
                      cacheWidth: decodeWidthFor(context, _refusePhotoSize),
                      errorBuilder: (_, _, _) => Center(
                        child: Icon(
                          Icons.broken_image_outlined,
                          color: c.textTertiary,
                        ),
                      ),
                    ),
            ),
          ),
        ),
      ),
    );
  }
}
