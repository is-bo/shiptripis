/// Manual EUR bank-details setup screen.
///
/// Modelled on the DZD CCP/RIP screen: holder name, bank country (chosen as
/// the EUR preference), IBAN or account number, SWIFT/BIC, bank name and a
/// bank document upload. The server validates and reviews the details before
/// the first manual EUR payout.
library;

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart' show ImageSource, XFile;

import '../../app/app_state.dart';
import '../../core/api/api_exception.dart';
import '../../core/api/error_codes.dart';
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
import '../../l10n/app_localizations.dart';
import '../auth/email_gate.dart';
import '../common/status_copy.dart';

class EurManualSetupScreen extends ConsumerWidget {
  const EurManualSetupScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = L.of(context);
    final session = ref.watch(accountSessionProvider);
    final summary = ref.watch(payoutMethodsProvider);
    return AppScaffold(
      topBar: AppTopBar(title: l.payoutEurManualTitle, showBack: true),
      body: AsyncView(
        value: summary,
        onRetry: () => ref.invalidate(payoutMethodsProvider),
        loading: () => const Padding(
          padding: EdgeInsets.all(AppSpace.gutter),
          child: SkeletonDetail(),
        ),
        data: (methods) {
          final eur = methods.eur;
          if (session != null &&
              methods.setupAvailable &&
              eur?.canEditManualProfile == true &&
              eur?.isManual == true &&
              (eur?.country ?? '').isNotEmpty) {
            return _EurManualForm(
              key: ValueKey(session),
              session: session,
              revision: methods.revisionFor('EUR'),
              country: eur!.country!,
              readingAvailability: summary.isLoading || summary.hasError,
              availabilityError: summary.error,
            );
          }
          final reason =
              methods.setupUnavailableReason ?? eur?.unavailableReason;
          return ListView(
            padding: AppScrollPadding.page(context),
            children: [
              InfoNotice(
                message:
                    payoutSetupReasonLabel(context, reason) ??
                    l.payoutSetupUnavailable,
                tone: StatusTone.waiting,
                icon: Icons.info_outline_rounded,
                actionLabel: reason == 'email_verification_required'
                    ? l.payoutSetupVerifyEmail
                    : l.actionRefresh,
                onAction: () async {
                  if (reason == 'email_verification_required') {
                    if (!await openVerifyEmail(context) || !context.mounted) {
                      return;
                    }
                  }
                  ref.invalidate(payoutMethodsProvider);
                },
              ),
            ],
          );
        },
      ),
    );
  }
}

class _EurManualForm extends ConsumerStatefulWidget {
  const _EurManualForm({
    required super.key,
    required this.session,
    required this.revision,
    required this.country,
    required this.readingAvailability,
    this.availabilityError,
  });

  final AccountSession session;
  final int revision;
  final String country;
  final bool readingAvailability;
  final Object? availabilityError;

  @override
  ConsumerState<_EurManualForm> createState() => _EurManualFormState();
}

class _EurManualFormState extends ConsumerState<_EurManualForm> {
  final _formKey = GlobalKey<FormState>();
  final _firstNameController = TextEditingController();
  final _lastNameController = TextEditingController();
  final _accountController = TextEditingController();
  final _bicController = TextEditingController();
  final _bankNameController = TextEditingController();

  XFile? _documentFile;
  String? _documentError;
  FieldErrorMap _fieldErrors = const FieldErrorMap.empty();
  bool _isSubmitting = false;
  bool _refreshRequired = false;
  bool _revisionChanged = false;
  bool _refreshingRevision = false;
  late int _revision;

  bool get _ownsSession => ref.read(accountSessionProvider) == widget.session;

  @override
  void initState() {
    super.initState();
    _revision = widget.revision;
  }

  @override
  void dispose() {
    _firstNameController.dispose();
    _lastNameController.dispose();
    _accountController.dispose();
    _bicController.dispose();
    _bankNameController.dispose();
    super.dispose();
  }

  Future<void> _pickImage(ImageSource source) async {
    try {
      final picked = await ref
          .read(pickGuardProvider)
          .pickImage(
            PickPurpose.payoutCheque,
            source: source,
            maxWidth: 2400,
            maxHeight: 2400,
            imageQuality: 85,
          );
      if (picked != null && mounted && _ownsSession) {
        setState(() {
          _documentFile = picked;
          _documentError = null;
        });
      }
    } on PickBlockedException catch (error) {
      if (!mounted || !_ownsSession) return;
      AppSnack.failure(
        context,
        null,
        fallback: L.of(context).pickBlocked(error),
      );
    } on Object catch (e) {
      if (!mounted || !_ownsSession) return;
      AppSnack.failure(context, e);
    }
  }

  void _showImageSourceDialog() {
    if (_isSubmitting || !mounted || !_ownsSession) return;
    FocusScope.of(context).unfocus();
    final l = L.of(context);
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: AppSpace.lg,
            vertical: AppSpace.md,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ListTile(
                leading: const Icon(Icons.camera_alt_rounded),
                title: Text(l.requestItemPhotoTakePhoto),
                onTap: () {
                  Navigator.of(ctx).pop();
                  _pickImage(ImageSource.camera);
                },
              ),
              ListTile(
                leading: const Icon(Icons.photo_library_rounded),
                title: Text(l.requestItemPhotoFromGallery),
                onTap: () {
                  Navigator.of(ctx).pop();
                  _pickImage(ImageSource.gallery);
                },
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _submit() async {
    if (_isSubmitting ||
        _refreshRequired ||
        widget.readingAvailability ||
        !mounted ||
        !_ownsSession) {
      return;
    }
    final l = L.of(context);
    setState(() {
      _documentError = null;
      _fieldErrors = const FieldErrorMap.empty();
    });
    final valid = _formKey.currentState?.validate() ?? false;
    if (_documentFile == null) {
      setState(() => _documentError = l.validationRequired);
      return;
    }
    if (!valid) return;

    FocusScope.of(context).unfocus();
    final revision = _revision;
    final file = _documentFile!;
    setState(() => _isSubmitting = true);

    try {
      final repo = ref.read(paymentRepositoryProvider);
      final proofRef = await repo.uploadPayoutProof(
        filePath: file.path,
        fileName: file.name.isNotEmpty ? file.name : 'bank_document.jpg',
      );
      if (!mounted || !_ownsSession) return;
      if (proofRef.isEmpty) throw StateError('Missing bank document reference');
      await repo.submitEurManualProfile(
        expectedRevision: revision,
        firstName: _firstNameController.text.trim(),
        lastName: _lastNameController.text.trim(),
        bankCountry: widget.country,
        iban: _normalize(_accountController.text),
        bic: _normalize(_bicController.text),
        bankName: _bankNameController.text.trim(),
        proofReference: proofRef,
      );
      if (!mounted || !_ownsSession) return;
      ref.invalidate(payoutMethodsProvider);
      AppSnack.success(context, l.payoutEurManualSubmitSuccess);
      context.pop(true);
    } on ApiException catch (e) {
      if (!mounted || !_ownsSession) return;
      if (e.code == ApiErrorCode.payoutProfileInvalid || e.statusCode == 409) {
        setState(() => _refreshRequired = true);
        await _refreshRevision();
        if (!mounted ||
            !_ownsSession ||
            _refreshRequired ||
            _revision != revision) {
          return;
        }
      }
      if (await handleEmailVerificationRequired(
        context,
        e,
        onConfirmed: () => ref.invalidate(payoutMethodsProvider),
      )) {
        return;
      }
      if (!mounted || !_ownsSession) return;
      setState(() => _fieldErrors = FieldErrorMap.from(e));
      AppSnack.failure(context, e);
    } on Object catch (e) {
      if (!mounted || !_ownsSession) return;
      AppSnack.failure(context, e);
    } finally {
      if (mounted) setState(() => _isSubmitting = false);
    }
  }

  Future<void> _refreshRevision() async {
    if (_refreshingRevision) return;
    setState(() => _refreshingRevision = true);
    try {
      final methods = await ref.read(paymentRepositoryProvider).payoutMethods();
      if (!mounted || !_ownsSession) return;
      final rev = methods.revisionFor('EUR');
      setState(() {
        _revisionChanged = _revisionChanged || rev != _revision;
        _revision = rev;
        _refreshRequired = false;
      });
      if (!methods.setupAvailable ||
          methods.eur?.canEditManualProfile != true) {
        ref.invalidate(payoutMethodsProvider);
      }
    } on Object catch (error) {
      if (mounted && _ownsSession) AppSnack.failure(context, error);
    } finally {
      if (mounted && _ownsSession) setState(() => _refreshingRevision = false);
    }
  }

  static String _normalize(String value) =>
      value.replaceAll(RegExp(r'\s+'), '').toUpperCase();

  String? _validateAccount(String? value) {
    final v = _normalize(value ?? '');
    if (v.isEmpty) return L.of(context).validationRequired;
    if (RegExp(r'^[A-Z]{2}[0-9]{2}[A-Z0-9]+$').hasMatch(v)) {
      final rearranged = '${v.substring(4)}${v.substring(0, 4)}';
      final digits = rearranged.split('').map((c) {
        final code = c.codeUnitAt(0);
        return code >= 65 && code <= 90 ? '${code - 55}' : c;
      }).join();
      final valid = BigInt.parse(digits) % BigInt.from(97) == BigInt.one;
      return valid ? null : L.of(context).validationEurManualAccount;
    }
    return RegExp(r'^[A-Z0-9]{6,34}$').hasMatch(v)
        ? null
        : L.of(context).validationEurManualAccount;
  }

  String? _validateBic(String? value) {
    final v = _normalize(value ?? '');
    if (v.isEmpty) return L.of(context).validationRequired;
    final shape = RegExp(r'^[A-Z0-9]{8}([A-Z0-9]{3})?$');
    final country = v.length >= 6 ? v.substring(4, 6) : '';
    return shape.hasMatch(v) && country == widget.country
        ? null
        : L.of(context).validationEurManualBic;
  }

  @override
  Widget build(BuildContext context) {
    final l = L.of(context);
    final text = Theme.of(context).textTheme;
    final c = context.colors;
    final validators = Validators.of(context);

    return Form(
      key: _formKey,
      child: SingleChildScrollView(
        padding: AppScrollPadding.page(context),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            InfoNotice(
              message: l.payoutEurManualScopeExplainer,
              tone: StatusTone.neutral,
              icon: Icons.info_outline_rounded,
            ),
            const SizedBox(height: AppSpace.lg),
            InfoNotice(
              message: l.payoutEurManualFeeNotice,
              tone: StatusTone.neutral,
              icon: Icons.payments_outlined,
            ),
            const SizedBox(height: AppSpace.lg),
            InfoNotice(
              message: l.payoutEurManualReviewNotice,
              tone: StatusTone.waiting,
              icon: Icons.verified_user_outlined,
            ),
            const SizedBox(height: AppSpace.lg),
            if (widget.availabilityError case final error?) ...[
              InfoNotice(
                message: describeFailure(context, error).body,
                actionLabel: l.actionRetry,
                onAction: () => ref.invalidate(payoutMethodsProvider),
              ),
              const SizedBox(height: AppSpace.lg),
            ],
            if (_refreshRequired || _revisionChanged) ...[
              InfoNotice(
                message: _refreshRequired
                    ? l.payoutRevisionChanged
                    : l.payoutEurManualRevisionChanged,
                tone: StatusTone.waiting,
                icon: Icons.sync_problem_outlined,
                actionLabel: _refreshRequired ? l.actionRefresh : null,
                onAction:
                    _refreshRequired && !_isSubmitting && !_refreshingRevision
                    ? _refreshRevision
                    : null,
              ),
              const SizedBox(height: AppSpace.lg),
            ],
            DetailRow(
              label: l.payoutEurBankCountryLabel,
              value: Text(
                _countryName(l, widget.country),
                style: text.bodyMedium,
              ),
            ),
            const SizedBox(height: AppSpace.lg),
            AppTextField(
              label: l.dzdFirstNameLabel,
              controller: _firstNameController,
              enabled: !_isSubmitting,
              isRequired: true,
              errorText: _fieldErrors['first_name'],
              textCapitalization: TextCapitalization.words,
              textInputAction: TextInputAction.next,
              validator: validators.required,
            ),
            const SizedBox(height: AppSpace.lg),
            AppTextField(
              label: l.dzdLastNameLabel,
              controller: _lastNameController,
              enabled: !_isSubmitting,
              isRequired: true,
              errorText: _fieldErrors['last_name'],
              textCapitalization: TextCapitalization.words,
              textInputAction: TextInputAction.next,
              validator: validators.required,
            ),
            const SizedBox(height: AppSpace.lg),
            AppTextField(
              label: l.payoutEurManualIbanLabel,
              controller: _accountController,
              enabled: !_isSubmitting,
              hint: l.payoutEurManualIbanHint,
              isRequired: true,
              errorText: _fieldErrors['iban'],
              textCapitalization: TextCapitalization.characters,
              textInputAction: TextInputAction.next,
              validator: _validateAccount,
            ),
            const SizedBox(height: AppSpace.lg),
            AppTextField(
              label: l.payoutEurManualBicLabel,
              controller: _bicController,
              enabled: !_isSubmitting,
              hint: l.payoutEurManualBicHint,
              isRequired: true,
              errorText: _fieldErrors['bic'],
              textCapitalization: TextCapitalization.characters,
              textInputAction: TextInputAction.next,
              validator: _validateBic,
            ),
            const SizedBox(height: AppSpace.lg),
            AppTextField(
              label: l.payoutEurManualBankNameLabel,
              controller: _bankNameController,
              enabled: !_isSubmitting,
              isRequired: true,
              errorText: _fieldErrors['bank_name'],
              textCapitalization: TextCapitalization.words,
              textInputAction: TextInputAction.done,
              validator: validators.required,
            ),
            const SizedBox(height: AppSpace.lg),
            AppCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(
                        Icons.document_scanner_outlined,
                        size: AppIconSize.medium,
                        color: c.brandInk,
                      ),
                      const SizedBox(width: AppSpace.sm),
                      Expanded(
                        child: Text(
                          l.payoutEurManualDocumentLabel,
                          style: text.titleSmall?.copyWith(
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: AppSpace.xs),
                  Text(
                    l.payoutEurManualDocumentHelper,
                    style: text.bodySmall?.copyWith(color: c.textSecondary),
                  ),
                  const SizedBox(height: AppSpace.md),
                  if (_documentFile != null) ...[
                    ClipRRect(
                      borderRadius: BorderRadius.circular(AppRadius.md),
                      child: LayoutBuilder(
                        builder: (context, constraints) => Image.file(
                          File(_documentFile!.path),
                          height: 180,
                          width: double.infinity,
                          fit: BoxFit.cover,
                          cacheWidth: decodeWidthFor(
                            context,
                            constraints.maxWidth,
                          ),
                          errorBuilder: (_, _, _) => Container(
                            height: 120,
                            color: c.surfaceSunken,
                            alignment: Alignment.center,
                            child: Icon(
                              Icons.broken_image_rounded,
                              color: c.textTertiary,
                            ),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: AppSpace.sm),
                    Align(
                      alignment: AlignmentDirectional.centerEnd,
                      child: TextButton.icon(
                        onPressed: _isSubmitting
                            ? null
                            : _showImageSourceDialog,
                        icon: const Icon(
                          Icons.edit_rounded,
                          size: AppIconSize.small,
                        ),
                        label: Text(l.payoutEurManualDocumentReplace),
                      ),
                    ),
                  ] else ...[
                    OutlinedButton.icon(
                      onPressed: _isSubmitting ? null : _showImageSourceDialog,
                      icon: const Icon(Icons.add_a_photo_outlined),
                      label: Text(l.payoutEurManualDocumentAdd),
                      style: OutlinedButton.styleFrom(
                        minimumSize: const Size(double.infinity, 52),
                      ),
                    ),
                  ],
                  if (_documentError != null) ...[
                    const SizedBox(height: AppSpace.sm),
                    Text(
                      _documentError!,
                      style: text.bodySmall?.copyWith(color: c.danger),
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(height: AppSpace.xxl),
            AppButton(
              label: l.payoutEurManualSubmitAction,
              variant: AppButtonVariant.primary,
              icon: Icons.check_circle_outline_rounded,
              isLoading: _isSubmitting,
              onPressed:
                  _isSubmitting ||
                      _refreshRequired ||
                      widget.readingAvailability
                  ? null
                  : _submit,
            ),
            const SizedBox(height: AppSpace.xxl),
          ],
        ),
      ),
    );
  }
}

String _countryName(L l, String country) => switch (country) {
  'FR' => l.countryNameFrance,
  'DE' => l.countryNameGermany,
  'ES' => l.countryNameSpain,
  'DZ' => l.countryNameAlgeria,
  'AE' => l.countryNameUnitedArabEmirates,
  'TR' => l.countryNameTurkiye,
  'CN' => l.countryNameChina,
  'QA' => l.countryNameQatar,
  'SA' => l.countryNameSaudiArabia,
  'MA' => l.countryNameMorocco,
  'TN' => l.countryNameTunisia,
  'GB' => l.countryNameUnitedKingdom,
  'US' => l.countryNameUnitedStates,
  'CA' => l.countryNameCanada,
  _ => country,
};
