/// Taking a different parcel at pickup: the traveler's choice sheet, the new
/// photo and agreement form, and the "can't take this one" refusal.
///
/// The server decides what is allowed and when the pickup code opens. No screen
/// here reveals or accepts a code while a difference is waiting, and no photo
/// URL is ever cached or logged.
library;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart' show CameraDevice, ImageSource;

import '../../app/app_state.dart';
import '../../core/api/api_exception.dart';
import '../../core/api/error_codes.dart';
import '../../core/media/photo_prepare.dart' show readHead, sniffImageType;
import '../../core/media/pick_blocked_message.dart';
import '../../core/media/pick_guard.dart';
import '../../core/session/session.dart';
import '../../data/repositories.dart';
import '../../design/components/feedback.dart';
import '../../design/components/forms.dart';
import '../../design/components/navigation.dart';
import '../../design/components/primitives.dart';
import '../../design/components/sheets.dart';
import '../../design/components/status.dart';
import '../../design/layout/app_scaffold.dart';
import '../../design/tokens.dart';
import '../../domain/deal.dart';
import '../../domain/parcel_catalogue.dart';
import '../../domain/problems.dart';
import '../../l10n/app_localizations.dart';
import '../problems/problem_widgets.dart';
import 'deal_parts.dart';
import 'parcel_refusal.dart';
import 'pickup_difference_parts.dart';
import 'pickup_difference_views.dart';

export 'pickup_difference_views.dart';

const _maxPhotoBytes = 10 * 1024 * 1024;
const _cameraMaxDimension = 1600.0;
const _cameraQuality = 85;

typedef _CategoryChoice = ({
  String category,
  String? subcategory,
  String label,
});

// ---------------------------------------------------------------------------
// 1.1: "No, it's different" button and choice sheet
// ---------------------------------------------------------------------------

/// "No, it's different" on the traveler's pickup check screen. Offers "Take it
/// anyway" and/or "Refuse it" as the server allows, falling back to the
/// delivery help sheet when neither is offered.
class DifferentParcelAction extends ConsumerWidget {
  const DifferentParcelAction({required this.deal, super.key});

  final Deal deal;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final problems = ref.watch(dealProblemsProvider(deal.id)).value;
    final canTake = deal.handover?.canDeclareDifference ?? false;
    final canRefuse =
        problems?.reportableKinds.contains(ProblemKind.pickupRefused) ?? false;
    return AppButton(
      label: L.of(context).collectNo,
      variant: AppButtonVariant.destructive,
      onPressed: () {
        if (!canTake && !canRefuse) {
          showDeliveryHelp(context, deal);
          return;
        }
        _showDifferentParcelSheet(context, deal);
      },
    );
  }
}

enum _DifferentChoice { take, refuse }

Future<void> _showDifferentParcelSheet(BuildContext context, Deal deal) async {
  final choice = await showAppSheet<_DifferentChoice>(
    context,
    builder: (_) => _DifferentParcelSheet(deal: deal),
  );
  if (choice == null || !context.mounted) return;
  final next = switch (choice) {
    _DifferentChoice.take => TakeDifferentParcelScreen(dealId: deal.id),
    _DifferentChoice.refuse => RefuseParcelScreen(dealId: deal.id),
  };
  await Navigator.of(
    context,
  ).push(MaterialPageRoute<void>(builder: (_) => next));
}

class _DifferentParcelSheet extends ConsumerWidget {
  const _DifferentParcelSheet({required this.deal});

  final Deal deal;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = L.of(context);
    final c = context.colors;
    final name = otherPerson(l, deal, isSender: false);
    final latestDeal = ref.watch(dealDetailProvider(deal.id)).value ?? deal;
    final problems = ref.watch(dealProblemsProvider(deal.id)).value;
    final canTake = latestDeal.handover?.canDeclareDifference ?? false;
    final canRefuse =
        problems?.reportableKinds.contains(ProblemKind.pickupRefused) ?? false;

    return AppSheet(
      title: l.differentParcelSheetTitle,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (canTake)
            _SheetOptionCard(
              icon: Icons.photo_camera_outlined,
              iconColor: c.success,
              iconBackground: c.successSoft,
              title: l.differentParcelTakeTitle,
              subtitle: l.differentParcelTakeSubtitle(name),
              onTap: () => Navigator.of(context).pop(_DifferentChoice.take),
            ),
          if (canTake && canRefuse) const SizedBox(height: AppSpace.md),
          if (canRefuse)
            _SheetOptionCard(
              icon: Icons.block_rounded,
              iconColor: c.danger,
              iconBackground: c.dangerSoft,
              title: l.differentParcelRefuseTitle,
              subtitle: l.differentParcelRefuseSubtitle(name),
              onTap: () => Navigator.of(context).pop(_DifferentChoice.refuse),
            ),
          const SizedBox(height: AppSpace.lg),
          HintLine(
            text: l.differentParcelWarning,
            icon: Icons.warning_amber_rounded,
            color: c.attention,
          ),
        ],
      ),
    );
  }
}

class _SheetOptionCard extends StatelessWidget {
  const _SheetOptionCard({
    required this.icon,
    required this.iconColor,
    required this.iconBackground,
    required this.title,
    required this.subtitle,
    required this.onTap,
  });

  final IconData icon;
  final Color iconColor;
  final Color iconBackground;
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final text = Theme.of(context).textTheme;
    return AppCard(
      color: c.surfaceSunken,
      semanticLabel: '$title. $subtitle',
      onTap: onTap,
      child: ExcludeSemantics(
        child: Row(
          children: [
            Container(
              width: AppSpace.minTapTarget,
              height: AppSpace.minTapTarget,
              decoration: BoxDecoration(
                color: iconBackground,
                borderRadius: AppRadius.rMd,
              ),
              child: Icon(icon, color: iconColor, size: AppIconSize.large),
            ),
            const SizedBox(width: AppSpace.md),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title, style: text.titleSmall),
                  const SizedBox(height: AppSpace.xs / 2),
                  Text(
                    subtitle,
                    style: text.bodySmall?.copyWith(color: c.textSecondary),
                  ),
                ],
              ),
            ),
            const SizedBox(width: AppSpace.sm),
            Icon(
              Icons.chevron_right_rounded,
              size: AppIconSize.large,
              color: c.textTertiary,
            ),
          ],
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// 1.2: "What are you taking?"
// ---------------------------------------------------------------------------

class _TakeFormModel extends ChangeNotifier {
  bool packaging = false;
  bool itemsOn = false;
  bool weightOn = false;
  bool categoryOn = false;
  _CategoryChoice? category;
  bool agreed = false;
  bool busy = false;
  String? error;

  bool get hasAnyChange => packaging || itemsOn || weightOn || categoryOn;

  void togglePackaging() {
    packaging = !packaging;
    error = null;
    notifyListeners();
  }

  void toggleItems() {
    itemsOn = !itemsOn;
    error = null;
    notifyListeners();
  }

  void toggleWeight() {
    weightOn = !weightOn;
    error = null;
    notifyListeners();
  }

  void toggleCategory() {
    categoryOn = !categoryOn;
    error = null;
    notifyListeners();
  }

  void setCategory(_CategoryChoice? value) {
    category = value;
    error = null;
    notifyListeners();
  }

  void setAgreed(bool value) {
    agreed = value;
    error = null;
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

class TakeDifferentParcelScreen extends ConsumerStatefulWidget {
  const TakeDifferentParcelScreen({required this.dealId, super.key});

  final int dealId;

  @override
  ConsumerState<TakeDifferentParcelScreen> createState() =>
      _TakeDifferentParcelScreenState();
}

class _TakeDifferentParcelScreenState
    extends ConsumerState<TakeDifferentParcelScreen> {
  final _photo = ValueNotifier<PickedDifferencePhoto?>(null);
  final _form = _TakeFormModel();
  final _items = TextEditingController();
  final _weight = TextEditingController();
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
    _items.dispose();
    _weight.dispose();
    super.dispose();
  }

  int? _parsedItems() {
    final parsed = int.tryParse(_items.text.trim());
    return parsed != null && parsed >= 1 && parsed <= 999 ? parsed : null;
  }

  double? _parsedWeight() {
    final parsed = parseDecimalInput(_weight.text);
    return parsed != null && parsed > 0 && parsed <= 9999.99 ? parsed : null;
  }

  String? _missingReason(L l) {
    if (_photo.value == null) return l.takeDifferentMissingPhoto;
    if (!_form.hasAnyChange) return l.takeDifferentMissingChange;
    if (_form.itemsOn && _parsedItems() == null) {
      return l.takeDifferentMissingItems;
    }
    if (_form.weightOn && _parsedWeight() == null) {
      return l.takeDifferentMissingWeight;
    }
    if (_form.categoryOn && _form.category == null) {
      return l.takeDifferentMissingCategory;
    }
    if (!_form.agreed) return l.takeDifferentMissingAgree;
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
            PickPurpose.pickupDifference,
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
      _photo.value = (
        path: picked.path,
        name: picked.name,
        takenAt: DateTime.now(),
      );
    } on PickBlockedException catch (error) {
      if (mounted && _sameSession) _form.setError(l.pickBlocked(error));
    } on Exception {
      if (mounted && _sameSession) _form.setError(l.profilePhotoPickFailed);
    }
  }

  Future<void> _pickCategory(List<ParcelCategory> roots) async {
    if (_form.busy || !mounted || !_sameSession) return;
    final l = L.of(context);
    final locale = Localizations.localeOf(context);
    final choices = _selectableCategories(roots, locale);
    final chosen = await showAppSheet<_CategoryChoice>(
      context,
      builder: (_) => AppChoiceSheet<_CategoryChoice>(
        title: l.takeDifferentCategoryLabel,
        selected: _form.category,
        options: [
          for (final choice in choices)
            AppSheetOption(value: choice, label: choice.label),
        ],
      ),
    );
    if (chosen != null && mounted && _sameSession) {
      _form.setCategory(chosen);
    }
  }

  Future<void> _submit(Deal deal) async {
    final l = L.of(context);
    if (_form.busy || !mounted || !_sameSession || _missingReason(l) != null) {
      return;
    }
    final photo = _photo.value!;
    final items = _form.itemsOn ? _parsedItems() : null;
    final weight = _form.weightOn ? _parsedWeight() : null;
    final cat = _form.categoryOn ? _form.category : null;

    _form
      ..error = null
      ..setBusy(true);
    try {
      await ref
          .read(handoverRepositoryProvider)
          .declareDifference(
            dealId: deal.id,
            photoPath: photo.path,
            photoFileName: photo.name,
            packaging: _form.packaging,
            items: items,
            weightKg: weight,
            category: cat?.category,
            subcategory: cat?.subcategory,
          );
      if (!mounted || !_sameSession) return;
      refreshVolatileState(ref);
      Navigator.of(context).pop();
    } on ApiException catch (error) {
      if (!mounted || !_sameSession) return;
      if (error.code == ApiErrorCode.pickupDifferenceNotAllowed) {
        final reason = error.stringExtra('reason') ?? '';
        final maxWeightKg = error.stringExtra('max_weight_kg');
        await Navigator.of(context).pushReplacement(
          MaterialPageRoute<void>(
            builder: (_) => CannotTakeParcelScreen(
              dealId: deal.id,
              reason: reason,
              maxWeightKg: maxWeightKg,
            ),
          ),
        );
        return;
      }
      if (error.isStale) refreshVolatileState(ref);
      _form.setError(_takeErrorMessage(context, error));
    } finally {
      if (mounted) _form.setBusy(false);
    }
  }

  String _takeErrorMessage(BuildContext context, ApiException error) {
    final l = L.of(context);
    if (error.kind == ApiFailureKind.offline ||
        error.kind == ApiFailureKind.timeout) {
      return l.problemErrorOffline;
    }
    if (error.statusCode == 413 ||
        error.code == ApiErrorCode.problemPhotoTooLarge) {
      return l.takeDifferentErrorPhotoTooLarge;
    }
    return switch (error.code) {
      ApiErrorCode.problemPhotoInvalid => l.problemPhotoInvalid,
      ApiErrorCode.problemPhotoUnavailable =>
        l.takeDifferentErrorPhotoUnavailable,
      ApiErrorCode.pickupDifferenceInvalid => l.takeDifferentErrorInvalid,
      ApiErrorCode.pickupAlreadyConfirmed => l.pickupAlreadyConfirmedBody,
      ApiErrorCode.dealNotPickupReady => l.pickupNotReadyBody,
      _ => describeFailure(context, error).body,
    };
  }

  @override
  Widget build(BuildContext context) {
    final l = L.of(context);
    final deal = ref.watch(dealDetailProvider(widget.dealId)).value;
    if (deal == null) {
      return AppScaffold(
        topBar: AppTopBar(title: l.takeDifferentTitle, showBack: true),
        body: DealGate(
          dealId: widget.dealId,
          builder: (_, _, _) => const SkeletonDetail(),
        ),
      );
    }

    final name = otherPerson(l, deal, isSender: false);
    final requestId = deal.deliveryRequestId;
    final deliveryPlaceId = requestId == null
        ? null
        : ref.watch(
            requestDetailProvider(
              requestId,
            ).select((v) => v.value?.deliveryPlace?.id),
          );

    return DismissKeyboardOnTap(
      child: AppScaffold(
        topBar: AppTopBar(
          title: l.takeDifferentTitle,
          showBack: true,
          actions: [DeliveryHelpLink(deal: deal)],
        ),
        footer: ListenableBuilder(
          listenable: Listenable.merge([_photo, _form, _items, _weight]),
          builder: (context, _) {
            final missing = _missingReason(l);
            return Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (missing != null) ...[
                  Text(
                    missing,
                    textAlign: TextAlign.center,
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: context.colors.textSecondary,
                    ),
                  ),
                  const SizedBox(height: AppSpace.sm),
                ],
                AppButton(
                  label: l.takeDifferentSubmit(name),
                  isLoading: _form.busy,
                  onPressed: missing == null ? () => _submit(deal) : null,
                ),
              ],
            );
          },
        ),
        body: ListView(
          padding: AppScrollPadding.pageWithFooter(context, top: AppSpace.xs),
          children: [
            // Photos stay isolated from typing and ticks via ValueListenableBuilder.
            Row(
              children: [
                Expanded(
                  child: PostedPhotoTile(
                    requestId: requestId,
                    pillLabel: asSentence(l.collectPhotoFrom(name)),
                  ),
                ),
                const SizedBox(width: AppSpace.sm + 2),
                Expanded(
                  child: ValueListenableBuilder<PickedDifferencePhoto?>(
                    valueListenable: _photo,
                    builder: (context, picked, _) =>
                        CameraPhotoTile(photo: picked, onTap: _takePhoto),
                  ),
                ),
              ],
            ),
            const SizedBox(height: AppSpace.lg),
            ListenableBuilder(
              listenable: _form,
              builder: (context, _) => _TakeFormFields(
                form: _form,
                itemsController: _items,
                weightController: _weight,
                deliveryPlaceId: deliveryPlaceId,
                onPickCategory: _pickCategory,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _TakeFormFields extends ConsumerWidget {
  const _TakeFormFields({
    required this.form,
    required this.itemsController,
    required this.weightController,
    required this.deliveryPlaceId,
    required this.onPickCategory,
  });

  final _TakeFormModel form;
  final TextEditingController itemsController;
  final TextEditingController weightController;
  final int? deliveryPlaceId;
  final Future<void> Function(List<ParcelCategory> roots) onPickCategory;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = L.of(context);
    final text = Theme.of(context).textTheme;
    final categories = form.categoryOn
        ? ref.watch(parcelCategoriesProvider(deliveryPlaceId))
        : null;
    final agreeFull =
        '${l.takeDifferentAgreeLead}${l.takeDifferentAgreeBold}${l.takeDifferentAgreeEnd}';
    final itemsField = AppTextField(
      label: l.takeDifferentItemsLabel,
      controller: itemsController,
      keyboardType: TextInputType.number,
      textInputAction: form.weightOn
          ? TextInputAction.next
          : TextInputAction.done,
      isRequired: true,
      starred: false,
      enabled: !form.busy,
      inputFormatters: [
        FilteringTextInputFormatter.digitsOnly,
        LengthLimitingTextInputFormatter(3),
      ],
    );
    final weightField = AppTextField(
      label: l.takeDifferentWeightLabel,
      controller: weightController,
      unit: l.requestWeightUnit,
      keyboardType: const TextInputType.numberWithOptions(decimal: true),
      textInputAction: TextInputAction.done,
      isRequired: true,
      starred: false,
      enabled: !form.busy,
      inputFormatters: [
        FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]')),
        LengthLimitingTextInputFormatter(7),
      ],
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(l.takeDifferentWhatsDifferent, style: text.titleSmall),
        const SizedBox(height: AppSpace.sm),
        Wrap(
          spacing: AppSpace.sm,
          runSpacing: AppSpace.sm,
          children: [
            FilterChip(
              label: Text(l.takeDifferentChipPackaging),
              selected: form.packaging,
              onSelected: form.busy ? null : (_) => form.togglePackaging(),
            ),
            FilterChip(
              label: Text(l.takeDifferentChipItems),
              selected: form.itemsOn,
              onSelected: form.busy ? null : (_) => form.toggleItems(),
            ),
            FilterChip(
              label: Text(l.takeDifferentChipWeight),
              selected: form.weightOn,
              onSelected: form.busy ? null : (_) => form.toggleWeight(),
            ),
            FilterChip(
              label: Text(l.takeDifferentChipAnotherItem),
              selected: form.categoryOn,
              onSelected: form.busy ? null : (_) => form.toggleCategory(),
            ),
          ],
        ),
        if (form.itemsOn || form.weightOn) ...[
          const SizedBox(height: AppSpace.md),
          if (form.itemsOn && form.weightOn && hasRoomBeside(context))
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(child: itemsField),
                const SizedBox(width: AppSpace.md),
                Expanded(child: weightField),
              ],
            )
          else ...[
            if (form.itemsOn) itemsField,
            if (form.weightOn) weightField,
          ],
        ],
        if (form.categoryOn) ...[
          const SizedBox(height: AppSpace.sm),
          if (categories != null && categories.hasError && !categories.hasValue)
            InlineFailure(
              error: categories.error,
              onRetry: () =>
                  ref.invalidate(parcelCategoriesProvider(deliveryPlaceId)),
            )
          else
            AppSelectField(
              label: l.takeDifferentCategoryLabel,
              placeholder: l.takeDifferentCategoryPlaceholder,
              value: form.category?.label,
              isRequired: true,
              enabled: !form.busy && (categories?.hasValue ?? false),
              onTap: () {
                final roots = categories?.value;
                if (roots != null) onPickCategory(roots);
              },
            ),
        ],
        const SizedBox(height: AppSpace.sm),
        AppCard(
          padding: const EdgeInsets.symmetric(
            horizontal: AppSpace.sm,
            vertical: AppSpace.xs,
          ),
          child: AppCheckTile(
            value: form.agreed,
            onChanged: form.busy ? null : form.setAgreed,
            title: agreeFull,
            titleSpan: TextSpan(
              children: [
                TextSpan(text: l.takeDifferentAgreeLead),
                TextSpan(
                  text: l.takeDifferentAgreeBold,
                  style: text.bodyMedium?.copyWith(fontWeight: FontWeight.w700),
                ),
                TextSpan(text: l.takeDifferentAgreeEnd),
              ],
            ),
          ),
        ),
        if (form.error != null) ...[
          const SizedBox(height: AppSpace.md),
          Semantics(
            liveRegion: true,
            child: InfoNotice(
              message: form.error!,
              tone: StatusTone.bad,
              icon: Icons.error_outline_rounded,
            ),
          ),
        ],
      ],
    );
  }
}

List<_CategoryChoice> _selectableCategories(
  List<ParcelCategory> roots,
  Locale locale,
) {
  final out = <_CategoryChoice>[];
  for (final root in roots) {
    final rootLabel = root.localizedLabel(locale);
    if (root.selectable) {
      out.add((category: root.key, subcategory: null, label: rootLabel));
    }
    for (final child in root.children) {
      if (child.selectable) {
        out.add((
          category: root.key,
          subcategory: child.key,
          label: '$rootLabel · ${child.localizedLabel(locale)}',
        ));
      }
    }
  }
  return out;
}
