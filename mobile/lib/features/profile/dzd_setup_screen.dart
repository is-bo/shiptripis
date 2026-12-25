/// DZD payout profile (CCP / RIP) setup screen.
///
/// Implements the H6A contract:
/// - Strictly six inputs:
///   1. First name
///   2. Last name
///   3. CCP account number
///   4. CCP key (2 digits)
///   5. RIP (20 digits)
///   6. Crossed-cheque photo upload
/// - Absolutely NO NIP (national identification number) field.
/// - Mandated crossed cheque copy across EN/FR/AR.
/// - Clear notice that profile updates apply only to future payouts and that
///   accepting DZD for future payments is chosen separately.
library;

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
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
import '../../design/components/sheets.dart';
import '../../design/components/status.dart';
import '../../design/layout/app_scaffold.dart';
import '../../design/tokens.dart';
import '../../l10n/app_localizations.dart';
import '../auth/email_gate.dart';
import '../common/status_copy.dart';

class DzdSetupScreen extends ConsumerWidget {
  const DzdSetupScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = L.of(context);
    final session = ref.watch(accountSessionProvider);
    final summary = ref.watch(payoutMethodsProvider);
    final methods = summary.asData?.value;
    if (methods != null &&
        session != null &&
        methods.setupAvailable &&
        methods.dzd?.canEditProfile == true) {
      return _DzdForm(
        key: ValueKey(session),
        session: session,
        revision: methods.revisionFor('DZD'),
        readingAvailability: summary.isLoading || summary.hasError,
        availabilityError: summary.error,
      );
    }

    return AppScaffold(
      topBar: AppTopBar(
        title: l.dzdFormTitle,
        subtitle: l.dzdFormSubtitle,
        showBack: true,
      ),
      body: AsyncView(
        value: summary,
        onRetry: () => ref.invalidate(payoutMethodsProvider),
        loading: () => const Padding(
          padding: EdgeInsets.all(AppSpace.gutter),
          child: SkeletonDetail(),
        ),
        data: (methods) {
          final reason =
              methods.setupUnavailableReason ?? methods.dzd?.unavailableReason;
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

class _DzdForm extends ConsumerStatefulWidget {
  const _DzdForm({
    required super.key,
    required this.session,
    required this.revision,
    required this.readingAvailability,
    this.availabilityError,
  });

  final AccountSession session;
  final int revision;
  final bool readingAvailability;
  final Object? availabilityError;

  @override
  ConsumerState<_DzdForm> createState() => _DzdFormState();
}

class _DzdFormState extends ConsumerState<_DzdForm> {
  final _formKey = GlobalKey<FormState>();

  final _firstNameController = TextEditingController();
  final _lastNameController = TextEditingController();
  final _ccpNumberController = TextEditingController();
  final _ccpKeyController = TextEditingController();
  final _ripController = TextEditingController();

  XFile? _chequeFile;
  String? _chequeError;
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
    _ccpNumberController.dispose();
    _ccpKeyController.dispose();
    _ripController.dispose();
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
          _chequeFile = picked;
          _chequeError = null;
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

  Future<void> _showImageSourceDialog() async {
    if (_isSubmitting || !mounted || !_ownsSession) return;
    FocusScope.of(context).unfocus();
    final source = await showAppSheet<ImageSource>(
      context,
      builder: (sheetContext) {
        final l = L.of(sheetContext);
        return AppChoiceSheet<ImageSource>(
          title: l.dzdChequeProofLabel,
          selected: null,
          options: [
            AppSheetOption(
              value: ImageSource.camera,
              label: l.requestItemPhotoTakePhoto,
              icon: Icons.camera_alt_rounded,
            ),
            AppSheetOption(
              value: ImageSource.gallery,
              label: l.requestItemPhotoFromGallery,
              icon: Icons.photo_library_rounded,
            ),
          ],
        );
      },
    );
    if (source == null || !mounted || !_ownsSession) return;
    await _pickImage(source);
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
      _chequeError = null;
      _fieldErrors = const FieldErrorMap.empty();
    });

    final valid = _formKey.currentState?.validate() ?? false;
    if (_chequeFile == null) {
      setState(() => _chequeError = l.validationRequired);
      return;
    }
    if (!valid) return;

    FocusScope.of(context).unfocus();
    final revision = _revision;
    final file = _chequeFile!;
    setState(() => _isSubmitting = true);

    try {
      final repo = ref.read(paymentRepositoryProvider);
      final proofRef = await repo.uploadPayoutProof(
        filePath: file.path,
        fileName: file.name.isNotEmpty ? file.name : 'cheque_barre.jpg',
      );
      if (!mounted || !_ownsSession) return;
      if (proofRef.isEmpty) throw StateError('Missing cheque proof reference');
      await repo.submitDzdProfile(
        expectedRevision: revision,
        firstName: _firstNameController.text.trim(),
        lastName: _lastNameController.text.trim(),
        ccpNumber: _ccpNumberController.text.trim(),
        ccpKey: _ccpKeyController.text.trim(),
        rip: _ripController.text.trim(),
        proofReference: proofRef,
      );

      if (!mounted || !_ownsSession) return;
      ref.invalidate(payoutMethodsProvider);
      AppSnack.success(context, l.dzdSubmitSuccess);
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
      final rev = methods.revisionFor('DZD');
      setState(() {
        _revisionChanged = _revisionChanged || rev != _revision;
        _revision = rev;
        _refreshRequired = false;
      });
      if (!methods.setupAvailable || methods.dzd?.canEditProfile != true) {
        ref.invalidate(payoutMethodsProvider);
      }
    } on Object catch (error) {
      if (mounted && _ownsSession) AppSnack.failure(context, error);
    } finally {
      if (mounted && _ownsSession) setState(() => _refreshingRevision = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = L.of(context);
    final text = Theme.of(context).textTheme;
    final c = context.colors;
    final validators = Validators.of(context);
    final sideBySide = hasRoomBeside(context);

    final firstNameField = AppTextField(
      label: l.dzdFirstNameLabel,
      labelInside: true,
      controller: _firstNameController,
      enabled: !_isSubmitting,
      isRequired: true,
      starred: false,
      errorText: _fieldErrors['first_name'],
      textCapitalization: TextCapitalization.words,
      textInputAction: TextInputAction.next,
      validator: (v) =>
          (v == null || v.trim().isEmpty) ? l.validationRequired : null,
    );
    final lastNameField = AppTextField(
      label: l.dzdLastNameLabel,
      labelInside: true,
      controller: _lastNameController,
      enabled: !_isSubmitting,
      isRequired: true,
      starred: false,
      errorText: _fieldErrors['last_name'],
      textCapitalization: TextCapitalization.words,
      textInputAction: TextInputAction.next,
      validator: (v) =>
          (v == null || v.trim().isEmpty) ? l.validationRequired : null,
    );
    final ccpNumberField = AppTextField(
      label: l.dzdCcpNumberLabel,
      labelInside: true,
      controller: _ccpNumberController,
      enabled: !_isSubmitting,
      hint: l.dzdCcpNumberHint,
      isRequired: true,
      starred: false,
      errorText: _fieldErrors['ccp_number'],
      keyboardType: TextInputType.number,
      textInputAction: TextInputAction.next,
      inputFormatters: _postalDigits,
      validator: (v) => validators.digits(
        v,
        minLength: 1,
        maxLength: 10,
        malformedMessage: l.validationCcpNumberDigits,
      ),
    );
    final ccpKeyField = AppTextField(
      label: l.dzdCcpKeyShortLabel,
      labelInside: true,
      controller: _ccpKeyController,
      enabled: !_isSubmitting,
      hint: l.dzdCcpKeyHint,
      isRequired: true,
      starred: false,
      errorText: _fieldErrors['ccp_key'],
      keyboardType: TextInputType.number,
      textInputAction: TextInputAction.next,
      maxLength: 2,
      inputFormatters: _postalDigits,
      validator: (v) => validators.digits(
        v,
        minLength: 2,
        maxLength: 2,
        malformedMessage: l.validationCcpKeyDigits,
      ),
    );

    return DismissKeyboardOnTap(
      child: AppScaffold(
        topBar: AppTopBar(
          title: l.dzdFormTitle,
          subtitle: l.dzdFormSubtitle,
          showBack: true,
        ),
        body: Form(
          key: _formKey,
          child: SingleChildScrollView(
            padding: AppScrollPadding.pageWithFooter(context, top: AppSpace.sm),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (widget.availabilityError case final error?) ...[
                  InfoNotice(
                    message: describeFailure(context, error).body,
                    actionLabel: l.actionRetry,
                    onAction: () => ref.invalidate(payoutMethodsProvider),
                  ),
                  const SizedBox(height: AppSpace.md),
                ],
                if (_refreshRequired || _revisionChanged) ...[
                  InfoNotice(
                    message: _refreshRequired
                        ? l.payoutRevisionChanged
                        : l.payoutDzdRevisionChanged,
                    tone: StatusTone.waiting,
                    icon: Icons.sync_problem_outlined,
                    actionLabel: _refreshRequired ? l.actionRefresh : null,
                    onAction:
                        _refreshRequired &&
                            !_isSubmitting &&
                            !_refreshingRevision
                        ? _refreshRevision
                        : null,
                  ),
                  const SizedBox(height: AppSpace.md),
                ],

                // Account holder identity
                if (sideBySide)
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(child: firstNameField),
                      const SizedBox(width: AppSpace.md),
                      Expanded(child: lastNameField),
                    ],
                  )
                else ...[
                  firstNameField,
                  const SizedBox(height: AppSpace.md),
                  lastNameField,
                ],
                const SizedBox(height: AppSpace.md),

                // Postal account details
                if (sideBySide)
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(flex: 2, child: ccpNumberField),
                      const SizedBox(width: AppSpace.md),
                      Expanded(flex: 1, child: ccpKeyField),
                    ],
                  )
                else ...[
                  ccpNumberField,
                  const SizedBox(height: AppSpace.md),
                  ccpKeyField,
                ],
                const SizedBox(height: AppSpace.md),

                AppTextField(
                  label: l.dzdRipFieldLabel,
                  labelInside: true,
                  controller: _ripController,
                  enabled: !_isSubmitting,
                  hint: l.dzdRipHint,
                  isRequired: true,
                  starred: false,
                  errorText: _fieldErrors['rip'],
                  keyboardType: TextInputType.number,
                  textInputAction: TextInputAction.done,
                  maxLength: 20,
                  inputFormatters: _postalDigits,
                  validator: (v) => validators.digits(
                    v,
                    minLength: 20,
                    maxLength: 20,
                    malformedMessage: l.validationRipDigits,
                  ),
                ),
                const SizedBox(height: AppSpace.md),

                // Mandated crossed cheque photo row (verbatim EN/FR/AR copy)
                AppRowCard(
                  children: [
                    AppRow(
                      leading: Container(
                        width: 40,
                        height: 40,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: c.surfaceSunken,
                          borderRadius: AppRadius.rSm,
                        ),
                        child: Icon(
                          Icons.photo_camera_outlined,
                          size: AppIconSize.medium,
                          color: c.brandInk,
                        ),
                      ),
                      title: l.dzdChequeProofLabel,
                      subtitle: l.dzdChequeProofHelper,
                      onTap: _isSubmitting ? null : _showImageSourceDialog,
                    ),
                    if (_chequeFile != null)
                      Padding(
                        padding: const EdgeInsets.only(
                          top: AppSpace.sm,
                          bottom: AppSpace.sm,
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            ClipRRect(
                              borderRadius: BorderRadius.circular(AppRadius.md),
                              // Decoded at the preview's width; the upload
                              // still sends the picked file itself.
                              child: LayoutBuilder(
                                builder: (context, constraints) => Image.file(
                                  File(_chequeFile!.path),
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
                            const SizedBox(height: AppSpace.xs),
                            Wrap(
                              alignment: WrapAlignment.end,
                              spacing: AppSpace.sm,
                              children: [
                                TextButton.icon(
                                  onPressed: _isSubmitting
                                      ? null
                                      : _showImageSourceDialog,
                                  icon: const Icon(
                                    Icons.edit_rounded,
                                    size: AppIconSize.small,
                                  ),
                                  label: Text(l.dzdChequeReplacePhoto),
                                ),
                                TextButton.icon(
                                  onPressed: _isSubmitting
                                      ? null
                                      : () =>
                                            setState(() => _chequeFile = null),
                                  style: TextButton.styleFrom(
                                    foregroundColor: c.danger,
                                  ),
                                  icon: const Icon(
                                    Icons.delete_outline_rounded,
                                    size: AppIconSize.small,
                                  ),
                                  label: Text(l.requestItemPhotoRemove),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    if (_chequeError != null)
                      Padding(
                        padding: const EdgeInsets.only(bottom: AppSpace.sm),
                        child: Text(
                          _chequeError!,
                          style: text.bodySmall?.copyWith(color: c.danger),
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: AppSpace.md),
                HintLine(
                  icon: Icons.lock_outline_rounded,
                  text: l.dzdPrivacyHint,
                ),
                const SizedBox(height: AppSpace.sm),
                HintLine(
                  icon: Icons.info_outline_rounded,
                  text: l.dzdSeparateChoiceHint,
                ),
              ],
            ),
          ),
        ),
        footer: AppButton(
          label: l.dzdSubmitAction,
          variant: AppButtonVariant.primary,
          isLoading: _isSubmitting,
          onPressed:
              _isSubmitting || _refreshRequired || widget.readingAvailability
              ? null
              : _submit,
        ),
      ),
    );
  }
}

final _postalDigits = [
  FilteringTextInputFormatter.allow(RegExp('[0-9٠-٩۰-۹]')),
  TextInputFormatter.withFunction(
    (_, value) => value.copyWith(
      text: value.text.replaceAllMapped(RegExp('[٠-٩۰-۹]'), (match) {
        final code = match[0]!.codeUnitAt(0);
        return (code - (code >= 0x06f0 ? 0x06f0 : 0x0660)).toString();
      }),
    ),
  ),
];
