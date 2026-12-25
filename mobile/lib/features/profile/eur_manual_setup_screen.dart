/// Manual EUR bank-details setup screen.
///
/// Modelled on the DZD CCP/RIP screen: bank country (chosen as the EUR
/// preference), holder name, IBAN or account number, SWIFT/BIC, bank name and
/// a bank document upload. The server validates and reviews the details before
/// the first manual EUR payout.
library;

import 'dart:io';
import 'dart:typed_data';

import 'package:file_selector/file_selector.dart' show XTypeGroup, openFile;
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
import '../../design/components/flag.dart';
import '../../design/components/forms.dart';
import '../../design/components/images.dart';
import '../../design/components/navigation.dart';
import '../../design/components/place.dart';
import '../../design/components/primitives.dart';
import '../../design/components/sheets.dart';
import '../../design/components/status.dart';
import '../../design/layout/app_scaffold.dart';
import '../../design/tokens.dart';
import '../../l10n/app_localizations.dart';
import '../auth/email_gate.dart';
import '../common/status_copy.dart';

/// Opens the system file chooser for a manual EUR bank document PDF.
///
/// A test replaces this provider so no real chooser opens.
final eurBankPdfPickerProvider = Provider<Future<XFile?> Function()>(
  (ref) =>
      () => openFile(
        acceptedTypeGroups: const [
          XTypeGroup(
            extensions: ['pdf'],
            uniformTypeIdentifiers: ['com.adobe.pdf'],
            mimeTypes: ['application/pdf'],
          ),
        ],
      ),
);

class EurManualSetupScreen extends ConsumerWidget {
  const EurManualSetupScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = L.of(context);
    final session = ref.watch(accountSessionProvider);
    final summary = ref.watch(payoutMethodsProvider);
    final methods = summary.asData?.value;
    final eur = methods?.eur;
    if (methods != null &&
        session != null &&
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

    return AppScaffold(
      topBar: AppTopBar(
        title: l.payoutEurManualTitle,
        subtitle: l.payoutEurManualSubtitle,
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
              methods.setupUnavailableReason ?? methods.eur?.unavailableReason;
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

enum _PdfProblem { invalid, tooLarge, failed }

enum _DocumentChoice { camera, gallery, pdf }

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
  /// The smallest bank document PDF the server accepts (16 bytes).
  static const _minPdfBytes = 16;

  /// The largest bank document PDF the server accepts (8 MiB).
  static const _maxPdfBytes = 8 * 1024 * 1024;

  final _formKey = GlobalKey<FormState>();
  final _firstNameController = TextEditingController();
  final _lastNameController = TextEditingController();
  final _accountController = TextEditingController();
  final _bicController = TextEditingController();
  final _bankNameController = TextEditingController();

  XFile? _documentFile;
  Uint8List? _documentPdf;
  String? _documentError;
  bool _pickingDocument = false;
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
    if (_pickingDocument || _isSubmitting || !mounted || !_ownsSession) return;
    setState(() => _pickingDocument = true);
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
      if (!mounted || !_ownsSession) return;
      setState(() {
        _pickingDocument = false;
        if (picked != null) {
          _documentFile = picked;
          _documentPdf = null;
          _documentError = null;
        }
      });
    } on PickBlockedException catch (error) {
      if (!mounted || !_ownsSession) return;
      setState(() => _pickingDocument = false);
      AppSnack.failure(
        context,
        null,
        fallback: L.of(context).pickBlocked(error),
      );
    } on Object catch (e) {
      if (!mounted || !_ownsSession) return;
      setState(() => _pickingDocument = false);
      AppSnack.failure(context, e);
    }
  }

  Future<void> _pickPdf() async {
    if (_pickingDocument || _isSubmitting || !mounted || !_ownsSession) return;
    FocusScope.of(context).unfocus();
    setState(() {
      _pickingDocument = true;
      _documentError = null;
    });
    try {
      final picked = await ref.read(eurBankPdfPickerProvider)();
      if (!mounted || !_ownsSession) return;
      if (picked == null) {
        setState(() => _pickingDocument = false);
        return;
      }
      final result = await _readPdf(picked);
      if (!mounted || !_ownsSession) return;
      final l = L.of(context);
      setState(() {
        _pickingDocument = false;
        if (result.bytes != null) {
          _documentPdf = result.bytes;
          _documentFile = null;
          _documentError = null;
        } else {
          _documentError = switch (result.problem) {
            _PdfProblem.invalid => l.payoutEurManualPdfInvalid,
            _PdfProblem.tooLarge => l.payoutEurManualPdfTooLarge,
            _ => l.payoutEurManualPdfFailed,
          };
        }
      });
    } on Object {
      if (!mounted || !_ownsSession) return;
      setState(() {
        _pickingDocument = false;
        _documentError = L.of(context).payoutEurManualPdfFailed;
      });
    }
  }

  /// Checks the PDF choice and keeps at most [_maxPdfBytes] in memory.
  ///
  /// Only the `.pdf` name, a size from 16 bytes up to 8 MiB, a bounded read
  /// and the `%PDF-` prefix are checked here; the server validates the
  /// contents.
  Future<({Uint8List? bytes, _PdfProblem? problem})> _readPdf(
    XFile picked,
  ) async {
    if (!picked.name.toLowerCase().endsWith('.pdf')) {
      return (bytes: null, problem: _PdfProblem.invalid);
    }
    try {
      final size = await picked.length();
      if (size < _minPdfBytes) {
        return (bytes: null, problem: _PdfProblem.invalid);
      }
      if (size > _maxPdfBytes) {
        return (bytes: null, problem: _PdfProblem.tooLarge);
      }
      final builder = BytesBuilder(copy: false);
      await for (final chunk in picked.openRead()) {
        if (!mounted || !_ownsSession) {
          return (bytes: null, problem: _PdfProblem.failed);
        }
        if (builder.length + chunk.length > _maxPdfBytes) {
          return (bytes: null, problem: _PdfProblem.tooLarge);
        }
        builder.add(chunk);
      }
      final bytes = builder.takeBytes();
      final isPdf =
          bytes.length >= _minPdfBytes &&
          bytes[0] == 0x25 && // %
          bytes[1] == 0x50 && // P
          bytes[2] == 0x44 && // D
          bytes[3] == 0x46 && // F
          bytes[4] == 0x2D; // -
      return isPdf
          ? (bytes: bytes, problem: null)
          : (bytes: null, problem: _PdfProblem.invalid);
    } on Object {
      return (bytes: null, problem: _PdfProblem.failed);
    }
  }

  Future<void> _showDocumentSourceDialog() async {
    if (_isSubmitting || _pickingDocument || !mounted || !_ownsSession) return;
    FocusScope.of(context).unfocus();
    final choice = await showAppSheet<_DocumentChoice>(
      context,
      builder: (sheetContext) {
        final l = L.of(sheetContext);
        return AppChoiceSheet<_DocumentChoice>(
          title: l.payoutEurManualDocumentLabel,
          selected: null,
          options: [
            AppSheetOption(
              value: _DocumentChoice.camera,
              label: l.requestItemPhotoTakePhoto,
              icon: Icons.camera_alt_rounded,
            ),
            AppSheetOption(
              value: _DocumentChoice.gallery,
              label: l.requestItemPhotoFromGallery,
              icon: Icons.photo_library_rounded,
            ),
            AppSheetOption(
              value: _DocumentChoice.pdf,
              label: l.payoutEurManualPickPdf,
              icon: Icons.picture_as_pdf_outlined,
            ),
          ],
        );
      },
    );
    if (choice == null || !mounted || !_ownsSession) return;
    switch (choice) {
      case _DocumentChoice.camera:
        await _pickImage(ImageSource.camera);
      case _DocumentChoice.gallery:
        await _pickImage(ImageSource.gallery);
      case _DocumentChoice.pdf:
        await _pickPdf();
    }
  }

  Future<void> _submit() async {
    if (_isSubmitting ||
        _pickingDocument ||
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
    final image = _documentFile;
    final pdf = _documentPdf;
    if (image == null && pdf == null) {
      setState(() => _documentError = l.validationRequired);
      return;
    }
    if (!valid) return;

    FocusScope.of(context).unfocus();
    final revision = _revision;
    setState(() => _isSubmitting = true);

    try {
      final repo = ref.read(paymentRepositoryProvider);
      final String proofRef;
      if (pdf != null) {
        proofRef = await repo.uploadEurBankPdf(pdf);
      } else {
        final file = image!;
        proofRef = await repo.uploadPayoutProof(
          filePath: file.path,
          fileName: file.name.isNotEmpty ? file.name : 'bank_document.jpg',
        );
      }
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
      validator: validators.required,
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
      validator: validators.required,
    );
    final bicField = AppTextField(
      label: l.payoutEurManualBicLabel,
      labelInside: true,
      controller: _bicController,
      enabled: !_isSubmitting,
      isRequired: true,
      starred: false,
      errorText: _fieldErrors['bic'],
      textCapitalization: TextCapitalization.characters,
      textInputAction: TextInputAction.next,
      validator: _validateBic,
    );
    final bankNameField = AppTextField(
      label: l.payoutEurManualBankShortLabel,
      labelInside: true,
      controller: _bankNameController,
      enabled: !_isSubmitting,
      isRequired: true,
      starred: false,
      errorText: _fieldErrors['bank_name'],
      textCapitalization: TextCapitalization.words,
      textInputAction: TextInputAction.done,
      validator: validators.required,
    );

    return DismissKeyboardOnTap(
      child: AppScaffold(
        topBar: AppTopBar(
          title: l.payoutEurManualTitle,
          subtitle: l.payoutEurManualSubtitle,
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
                        : l.payoutEurManualRevisionChanged,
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

                AppRowCard(
                  children: [
                    AppRow(
                      leading: ClipRRect(
                        borderRadius: AppRadius.rXs,
                        child: SizedBox(
                          width: 28,
                          height: 20,
                          child: CountryFlag(widget.country),
                        ),
                      ),
                      title: countryDisplayName(l, widget.country),
                      subtitle: l.payoutEurBankCountrySub,
                    ),
                  ],
                ),
                const SizedBox(height: AppSpace.md),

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

                AppTextField(
                  label: l.payoutEurManualIbanLabel,
                  labelInside: true,
                  controller: _accountController,
                  enabled: !_isSubmitting,
                  helper: l.payoutEurManualIbanHint,
                  isRequired: true,
                  starred: false,
                  errorText: _fieldErrors['iban'],
                  textCapitalization: TextCapitalization.characters,
                  textInputAction: TextInputAction.next,
                  validator: _validateAccount,
                ),
                const SizedBox(height: AppSpace.md),

                if (sideBySide)
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(flex: 2, child: bicField),
                      const SizedBox(width: AppSpace.md),
                      Expanded(flex: 3, child: bankNameField),
                    ],
                  )
                else ...[
                  bicField,
                  const SizedBox(height: AppSpace.md),
                  bankNameField,
                ],
                const SizedBox(height: AppSpace.md),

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
                      title: l.payoutEurManualDocumentTitle,
                      subtitle: l.payoutEurManualDocumentSub,
                      onTap: _isSubmitting || _pickingDocument
                          ? null
                          : _showDocumentSourceDialog,
                    ),
                    if (_documentPdf != null || _documentFile != null)
                      Padding(
                        padding: const EdgeInsets.only(
                          top: AppSpace.sm,
                          bottom: AppSpace.sm,
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            if (_documentPdf != null)
                              Semantics(
                                label: l.payoutEurManualPdfSelected,
                                container: true,
                                child: ExcludeSemantics(
                                  child: AppInsetGroup(
                                    padding: const EdgeInsets.all(AppSpace.md),
                                    child: Row(
                                      children: [
                                        Icon(
                                          Icons.picture_as_pdf_outlined,
                                          size: AppIconSize.large,
                                          color: c.brandInk,
                                        ),
                                        const SizedBox(width: AppSpace.sm),
                                        Expanded(
                                          child: Text(
                                            l.payoutEurManualPdfSelected,
                                            style: text.bodyMedium?.copyWith(
                                              fontWeight: FontWeight.w600,
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              )
                            else
                              ClipRRect(
                                borderRadius: BorderRadius.circular(
                                  AppRadius.md,
                                ),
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
                            const SizedBox(height: AppSpace.xs),
                            Wrap(
                              alignment: WrapAlignment.end,
                              spacing: AppSpace.sm,
                              children: [
                                TextButton.icon(
                                  onPressed: _isSubmitting || _pickingDocument
                                      ? null
                                      : _showDocumentSourceDialog,
                                  icon: const Icon(
                                    Icons.edit_rounded,
                                    size: AppIconSize.small,
                                  ),
                                  label: Text(l.payoutEurManualDocumentReplace),
                                ),
                                TextButton.icon(
                                  onPressed: _isSubmitting || _pickingDocument
                                      ? null
                                      : () => setState(() {
                                          _documentFile = null;
                                          _documentPdf = null;
                                        }),
                                  style: TextButton.styleFrom(
                                    foregroundColor: c.danger,
                                  ),
                                  icon: const Icon(
                                    Icons.delete_outline_rounded,
                                    size: AppIconSize.small,
                                  ),
                                  label: Text(l.journeyPickupWindowRemove),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    if (_documentError != null)
                      Padding(
                        padding: const EdgeInsets.only(bottom: AppSpace.sm),
                        child: Text(
                          _documentError!,
                          style: text.bodySmall?.copyWith(color: c.danger),
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: AppSpace.md),
                HintLine(text: l.payoutEurManualHint),
              ],
            ),
          ),
        ),
        footer: AppButton(
          label: l.payoutEurManualSubmitAction,
          variant: AppButtonVariant.primary,
          isLoading: _isSubmitting,
          onPressed:
              _isSubmitting ||
                  _pickingDocument ||
                  _refreshRequired ||
                  widget.readingAvailability
              ? null
              : _submit,
        ),
      ),
    );
  }
}
