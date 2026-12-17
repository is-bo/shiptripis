/// The pickup handover.
///
/// One screen, two jobs, split by who is looking at it — because the two jobs
/// are opposites and putting them side by side is how a code ends up in the
/// wrong hands. The sender *reveals* a code; the traveller *types* one. There
/// is no state in which a party sees both affordances.
///
/// Three things this screen refuses to do:
///
/// * **Decide anything.** Whether a code can be shown, submitted, or is
///   already spent is read from `handover.can*` and `pickupConfirmedAt`. The
///   client never infers a permission from a deal status.
/// * **Keep the plaintext.** [RevealedCode] lives in this State object and
///   nowhere else — not in a provider, not in a route parameter, not in a
///   snackbar, not in a log. Leaving the screen destroys it.
/// * **Explain a refusal in the server's words.** Every failure branches on
///   [ApiErrorCode]; `attempts_remaining`, `locked_until` and
///   `requires_new_code` are read as structured extras into
///   [CodeAttemptOutcome] rather than parsed out of a sentence.
///
/// `recipient_not_set` gets its own copy on purpose. The traveller is standing
/// in front of the sender being told a code will not work, and the reason is
/// something only the sender can fix — so the message says that, rather than
/// implying the traveller mistyped.
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/app_state.dart';
import '../../app/router.dart';
import '../../core/api/api_exception.dart';
import '../../core/api/error_codes.dart';
import '../../core/format/locale_formats.dart';
import '../../core/session/session.dart';
import '../../data/repositories.dart';
import '../../design/components/codes.dart';
import '../../design/components/feedback.dart';
import '../../design/components/navigation.dart';
import '../../design/components/primitives.dart';
import '../../design/components/sheets.dart';
import '../../design/components/status.dart';
import '../../design/layout/app_scaffold.dart';
import '../../design/tokens.dart';
import '../../domain/deal.dart';
import '../../domain/delivery_request.dart' show ItemCategory;
import '../../domain/handover.dart';
import '../../l10n/app_localizations.dart';
import '../common/next_step.dart';
import '../common/parcel_context.dart';
import '../problems/problem_widgets.dart';

/// Handover codes are eight alphanumeric characters (`3F7KQP9M`). Declared
/// here so the entry field and the length check cannot drift apart.
const _pickupCodeLength = 8;

class PickupScreen extends ConsumerStatefulWidget {
  const PickupScreen({required this.dealId, super.key});

  final int dealId;

  @override
  ConsumerState<PickupScreen> createState() => _PickupScreenState();
}

class _PickupScreenState extends ConsumerState<PickupScreen> {
  final _code = TextEditingController();

  /// Sender-only plaintext, for as long as this screen is on screen.
  RevealedCode? _revealed;

  /// What the server said about the last rejected attempt.
  CodeAttemptOutcome? _attempt;

  String? _codeError;

  /// A refusal that is about the deal rather than about the code typed.
  String? _blocking;

  bool _busy = false;

  @override
  void dispose() {
    _code.dispose();
    _revealed = null;
    super.dispose();
  }

  bool get _isLockedOut {
    final until = _attempt?.lockedUntil;
    return until != null && until.isAfter(DateTime.now());
  }

  bool _isConfirmed(Deal deal) =>
      (deal.handover?.isPickupConfirmed ?? false) ||
      deal.pickupConfirmedAt != null;

  // -------------------------------------------------------------------------
  // Sender actions
  // -------------------------------------------------------------------------

  /// [allowed] is `viewer is the sender && handover.canRevealPickupCode`,
  /// computed at the call site. Re-checked here so the guard cannot be lost by
  /// a later edit that moves the button.
  Future<void> _reveal({required bool allowed}) async {
    if (!allowed || _busy) return;
    setState(() {
      _busy = true;
      _blocking = null;
    });
    try {
      final code = await ref
          .read(handoverRepositoryProvider)
          .revealPickupCode(widget.dealId);
      if (!mounted) return;
      setState(() => _revealed = code);
    } on ApiException catch (error) {
      if (!mounted) return;
      _applyFailure(error);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _rotate({required bool allowed}) async {
    if (!allowed || _busy) return;
    final l = L.of(context);

    final confirmed = await confirmAction(
      context,
      title: l.codeRotateConfirmTitle,
      body: l.codeRotateConfirmBody,
      confirmLabel: l.codeRotate,
      isDestructive: true,
    );
    if (!confirmed || !mounted) return;

    setState(() {
      _busy = true;
      _blocking = null;
    });
    try {
      final code = await ref
          .read(handoverRepositoryProvider)
          .rotatePickupCode(widget.dealId);
      if (!mounted) return;
      // Rotation supersedes the previous code server-side, so the rest of the
      // app must stop believing what it last read.
      refreshVolatileState(ref);
      setState(() => _revealed = code);
      AppSnack.success(context, l.codeRotated);
    } on ApiException catch (error) {
      if (!mounted) return;
      _applyFailure(error);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  // -------------------------------------------------------------------------
  // Traveller action
  // -------------------------------------------------------------------------

  Future<void> _submit() async {
    if (_busy || _isLockedOut) return;
    final l = L.of(context);
    final code = _code.text.trim();
    if (code.isEmpty) {
      setState(() => _codeError = l.validationRequired);
      return;
    }

    setState(() {
      _busy = true;
      _codeError = null;
      _blocking = null;
    });
    try {
      await ref
          .read(handoverRepositoryProvider)
          .submitPickupCode(dealId: widget.dealId, code: code);
      if (!mounted) return;
      refreshVolatileState(ref);
      _code.clear();
      setState(() {
        _attempt = null;
        _codeError = null;
        _blocking = null;
      });
      AppSnack.success(context, l.pickupCollectedTitle);
    } on ApiException catch (error) {
      if (!mounted) return;
      _applyFailure(error);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  // -------------------------------------------------------------------------
  // Failures
  // -------------------------------------------------------------------------

  void _applyFailure(ApiException error) {
    final l = L.of(context);

    if (error.code == ApiErrorCode.handoverCodeInvalid) {
      final outcome = CodeAttemptOutcome(
        attemptsRemaining: error.intExtra('attempts_remaining'),
        requiresNewCode: error.extras['requires_new_code'] == true,
      );
      setState(() {
        _attempt = outcome;
        _codeError = outcome.requiresNewCode
            ? l.codeRequiresNewCodeBody
            : l.codeIncorrect;
      });
      return;
    }

    if (error.code == ApiErrorCode.handoverCodeLocked) {
      setState(() {
        _attempt = CodeAttemptOutcome(
          lockedUntil: error.dateExtra('locked_until'),
        );
        _codeError = l.codeLockedTitle;
      });
      return;
    }

    if (error.code == ApiErrorCode.handoverRateLimited ||
        error.kind == ApiFailureKind.rateLimited) {
      final seconds = error.intExtra('retry_after_seconds');
      setState(() {
        _attempt = CodeAttemptOutcome(retryAfterSeconds: seconds);
        _codeError = seconds == null
            ? l.stateRateLimitedBody
            : l.codeRateLimitedBody(seconds);
      });
      return;
    }

    final deal = ref.read(dealDetailProvider(widget.dealId)).value;
    final viewerId = ref.read(accountProvider)?.id;
    final isSender =
        deal != null && viewerId != null && deal.isSender(viewerId);
    final blocking = switch (error.code) {
      ApiErrorCode.pickupAlreadyConfirmed => l.pickupAlreadyConfirmedBody,
      ApiErrorCode.dealNotFunded => l.pickupNotFundedBody,
      ApiErrorCode.dealNotPickupReady => l.pickupNotReadyBody,
      ApiErrorCode.recipientRequired =>
        isSender ? l.recipientRequiredBody : l.recipientRequiredTravelerBody,
      ApiErrorCode.recipientNotSet => l.recipientRequiredTravelerBody,
      _ => error.kind == ApiFailureKind.forbidden ? l.stateForbiddenBody : null,
    };

    if (blocking != null) {
      // The screen is describing a world that moved. Re-read it rather than
      // leaving the user with a stale set of buttons.
      if (error.isStale) refreshVolatileState(ref);
      setState(() {
        _blocking = blocking;
        _codeError = null;
        _revealed = null;
      });
      return;
    }

    AppSnack.failure(context, error);
  }

  // -------------------------------------------------------------------------
  // Navigation
  // -------------------------------------------------------------------------

  void _viewDelivery(Deal deal) {
    refreshVolatileState(ref);
    context.leaveHandoverForDeal(deal.id);
  }

  void _backToTrip(Deal deal) {
    refreshVolatileState(ref);
    context.returnToJourney(deal.journeyId);
  }

  // -------------------------------------------------------------------------
  // Build
  // -------------------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    final l = L.of(context);
    final account = ref.watch(accountProvider);
    final value = ref.watch(dealDetailProvider(widget.dealId));

    final deal = value.value;
    final viewerId = account?.id;
    final isSender =
        deal != null && viewerId != null && deal.isSender(viewerId);
    final handover = deal?.handover;
    final isConfirmed = deal != null && _isConfirmed(deal);

    // The reveal is gated on both facts, and the same expression feeds the
    // button and the action it calls.
    final canReveal =
        isSender && !isConfirmed && (handover?.canRevealPickupCode ?? false);
    final canSubmit =
        deal != null &&
        viewerId != null &&
        !isSender &&
        !isConfirmed &&
        (handover?.canSubmitPickupCode ?? false);

    final footer = _footer(
      deal,
      isSender: isSender,
      isConfirmed: isConfirmed,
      canReveal: canReveal,
      canSubmit: canSubmit,
    );

    return DismissKeyboardOnTap(
      child: AppScaffold(
        topBar: AppTopBar(title: l.pickupTitle, showBack: true),
        footer: footer,
        body: AsyncView<Deal>(
          value: value,
          onRetry: () => ref.invalidate(dealDetailProvider(widget.dealId)),
          loading: () => const Padding(
            padding: EdgeInsets.all(AppSpace.gutter),
            child: SkeletonDetail(),
          ),
          data: (loaded) {
            if (viewerId == null) return const SkeletonDetail();
            return ListView(
              padding: footer == null
                  ? AppScrollPadding.page(context)
                  : AppScrollPadding.pageWithFooter(context),
              children: _sections(
                loaded,
                viewerId: viewerId,
                canReveal: loaded.isSender(viewerId) ? canReveal : false,
                canSubmit: loaded.isSender(viewerId) ? false : canSubmit,
              ),
            );
          },
        ),
      ),
    );
  }

  Widget? _footer(
    Deal? deal, {
    required bool isSender,
    required bool isConfirmed,
    required bool canReveal,
    required bool canSubmit,
  }) {
    if (deal == null) return null;
    final l = L.of(context);
    if (isConfirmed) {
      if (isSender) {
        return AppButton(
          label: l.handoverViewDeliveryAction,
          icon: Icons.arrow_forward_rounded,
          onPressed: () => _viewDelivery(deal),
        );
      }
      return Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          AppButton(
            label: l.handoverBackToTripAction,
            icon: Icons.luggage_rounded,
            onPressed: () => _backToTrip(deal),
          ),
          const SizedBox(height: AppSpace.sm),
          AppButton(
            label: l.handoverViewDeliveryAction,
            variant: AppButtonVariant.secondary,
            onPressed: () => _viewDelivery(deal),
          ),
        ],
      );
    }
    if (isSender && canReveal && _revealed == null) {
      return AppButton(
        label: l.pickupSenderReveal,
        icon: Icons.visibility_rounded,
        isLoading: _busy,
        onPressed: () => _reveal(allowed: canReveal),
      );
    }
    if (!isSender && canSubmit) {
      return AppButton(
        label: l.pickupConfirmAction,
        isLoading: _busy,
        onPressed: _isLockedOut ? null : _submit,
      );
    }
    return null;
  }

  List<Widget> _sections(
    Deal deal, {
    required int viewerId,
    required bool canReveal,
    required bool canSubmit,
  }) {
    final l = L.of(context);
    final isSender = deal.isSender(viewerId);
    final confirmed = _isConfirmed(deal);

    return [
      _contextHeader(deal, isSender: isSender),
      const SizedBox(height: AppSpace.lg),

      if (_blocking != null) ...[
        InfoNotice(
          title: l.staleTitle,
          message: _blocking!,
          tone: StatusTone.waiting,
          icon: Icons.sync_problem_rounded,
        ),
        const SizedBox(height: AppSpace.lg),
      ],

      if (confirmed)
        ..._confirmed(deal, isSender: isSender)
      else if (isSender)
        ..._senderSections(deal: deal, canReveal: canReveal)
      else
        ..._travelerSections(deal: deal, canSubmit: canSubmit),
      if (!_busy) ...[
        const SizedBox(height: AppSpace.lg),
        DeliveryHelpButton(deal: deal, variant: AppButtonVariant.tertiary),
      ],
    ];
  }

  Widget _contextHeader(Deal deal, {required bool isSender}) {
    final l = L.of(context);
    final (from, to) = dealRouteLabels(deal);
    final parcel = deal.parcel;
    return ParcelContextHeader(
      perspective: isSender ? Perspective.sending : Perspective.carrying,
      title: dealParcelName(l, deal),
      category: parcel?.category ?? ItemCategory.unknown,
      fromLabel: from,
      toLabel: to,
      weightKg: parcel?.weightKg,
      counterpartyName: deal.counterparty?.name,
      trackingNumber: deal.trackingNumber,
      compact: true,
    );
  }

  Widget _headingAndInstruction(String title, String instruction) {
    final text = Theme.of(context).textTheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Semantics(
          header: true,
          child: Text(
            title,
            style: text.titleLarge?.copyWith(fontWeight: FontWeight.w700),
          ),
        ),
        const SizedBox(height: AppSpace.sm),
        Text(
          instruction,
          style: text.bodyMedium?.copyWith(color: context.colors.textSecondary),
        ),
      ],
    );
  }

  String _firstName(String? name) {
    final trimmed = (name ?? '').trim();
    if (trimmed.isEmpty) return '';
    return trimmed.split(RegExp(r'\s+')).first;
  }

  // -------------------------------------------------------------------------
  // Sender
  // -------------------------------------------------------------------------

  List<Widget> _senderSections({required Deal deal, required bool canReveal}) {
    final l = L.of(context);
    final revealed = _revealed;
    final recipientRecorded = deal.recipient?.recorded ?? false;
    final traveler = _firstName(deal.counterparty?.name);
    final instruction = traveler.isEmpty
        ? l.pickupSenderExplainer
        : l.pickupSenderInstruction(traveler);

    return [
      _headingAndInstruction(l.pickupSenderTitle, instruction),
      const SizedBox(height: AppSpace.lg),

      if (revealed != null) ...[
        // The single most important sentence on this screen: a code sent by
        // message is a code that confirms a pickup that never happened.
        InfoNotice(
          message: l.pickupSenderWarning,
          tone: StatusTone.action,
          icon: Icons.record_voice_over_rounded,
        ),
        const SizedBox(height: AppSpace.lg),
        CodeDisplay(
          // `code` is the plaintext that gets copied and spelled out;
          // `formatted` is the server's own grouping for reading aloud.
          code: revealed.code,
          formatted: revealed.formatted,
          label: l.pickupCodeLabel,
          caption: l.codeCopyForReading,
          onCopy: () => AppSnack.info(context, l.actionCopied),
        ),
      ],

      if (canReveal) ...[
        const SizedBox(height: AppSpace.lg),
        AppButton(
          label: l.codeRotate,
          icon: Icons.autorenew_rounded,
          variant: AppButtonVariant.secondary,
          onPressed: _busy ? null : () => _rotate(allowed: canReveal),
        ),
      ] else if (revealed == null) ...[
        const SizedBox(height: AppSpace.lg),
        if (deal.status == DealStatus.funded && !recipientRecorded)
          AppEmptyState(
            title: l.pickupAwaitingTitle,
            body: l.recipientRequiredBody,
            icon: Icons.person_add_alt_rounded,
            actionLabel: l.dealActionRecipient,
            onAction: () => context.openRecipient(deal.id),
            compact: true,
          )
        else
          AppEmptyState(
            title: l.pickupAwaitingTitle,
            body: l.pickupAwaitingSenderBody,
            icon: Icons.inventory_2_outlined,
            compact: true,
          ),
      ],
    ];
  }

  // -------------------------------------------------------------------------
  // Traveller
  // -------------------------------------------------------------------------

  List<Widget> _travelerSections({
    required Deal deal,
    required bool canSubmit,
  }) {
    final l = L.of(context);
    final locale = Localizations.localeOf(context);
    final lockedUntil = _attempt?.lockedUntil;
    final sender = _firstName(deal.counterparty?.name);
    final instruction = sender.isEmpty
        ? l.pickupTravelerExplainer
        : l.pickupTravelerInstruction(sender);

    final heading = _headingAndInstruction(l.pickupTravelerTitle, instruction);

    if (!canSubmit) {
      return [
        heading,
        const SizedBox(height: AppSpace.lg),
        AppEmptyState(
          title: l.pickupAwaitingTitle,
          body: (deal.recipient?.recorded ?? false)
              ? l.pickupAwaitingTravelerBody
              : l.recipientRequiredTravelerBody,
          icon: Icons.inventory_2_outlined,
        ),
      ];
    }

    return [
      heading,
      const SizedBox(height: AppSpace.lg),
      CodeEntryField(
        controller: _code,
        label: l.pickupCodeLabel,
        length: _pickupCodeLength,
        allowLetters: true,
        errorText: _codeError,
        attemptsRemaining: _attempt?.attemptsRemaining,
        enabled: !_busy && !_isLockedOut,
        onSubmitted: (_) => _submit(),
      ),

      if (lockedUntil != null && _isLockedOut) ...[
        const SizedBox(height: AppSpace.lg),
        InfoNotice(
          title: l.codeLockedTitle,
          message: l.codeLockedBody(LocaleFormats.time(locale, lockedUntil)),
          tone: StatusTone.bad,
          icon: Icons.lock_clock_rounded,
        ),
        const SizedBox(height: AppSpace.md),
        CodeCountdown(
          target: lockedUntil,
          // The lockout expiring only re-enables the field. Whether the code
          // works remains entirely the server's answer.
          onElapsed: () {
            if (mounted) setState(() => _codeError = null);
          },
        ),
      ],

    ];
  }

  // -------------------------------------------------------------------------
  // Confirmed
  // -------------------------------------------------------------------------

  List<Widget> _confirmed(Deal deal, {required bool isSender}) {
    final l = L.of(context);
    final locale = Localizations.localeOf(context);
    final text = Theme.of(context).textTheme;
    final success = StatusStyle.of(context, StatusTone.good);

    if (isSender) {
      return [
        AppCard(
          accent: StatusTone.good,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(
                    Icons.check_circle_rounded,
                    size: AppIconSize.large,
                    color: success.accent,
                  ),
                  const SizedBox(width: AppSpace.md),
                  Expanded(
                    child: Text(
                      l.pickupCollectedSenderTitle,
                      style: text.titleLarge?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: AppSpace.md),
              Text(
                l.pickupCollectedSenderBody,
                style: text.bodyMedium?.copyWith(
                  color: context.colors.textSecondary,
                ),
              ),
            ],
          ),
        ),
      ];
    }

    final handover = deal.handover;
    final availableAt =
        handover?.deliveryCodeAvailableAt ?? deal.deliveryCodeAvailableAt;
    return [
      AppCard(
        accent: StatusTone.good,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(
                  Icons.check_circle_rounded,
                  size: AppIconSize.large,
                  color: success.accent,
                ),
                const SizedBox(width: AppSpace.md),
                Expanded(
                  child: Text(
                    l.pickupCollectedTitle,
                    style: text.titleLarge?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: AppSpace.md),
            Text(
              l.pickupCollectedTravelerBody,
              style: text.bodyMedium?.copyWith(
                color: context.colors.textSecondary,
              ),
            ),
            if (availableAt != null) ...[
              const SizedBox(height: AppSpace.md),
              Text(
                l.pickupCollectedDeliveryFrom(
                  LocaleFormats.time(locale, availableAt),
                ),
                style: text.bodyMedium?.copyWith(
                  color: context.colors.textSecondary,
                ),
              ),
            ],
          ],
        ),
      ),
    ];
  }
}
