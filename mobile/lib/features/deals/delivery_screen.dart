/// The delivery handover, and the protection window that follows it.
///
/// ## The invariant this file is shaped around
///
/// **The traveller can never obtain the delivery code.** That is not enforced
/// here by remembering to check a boolean before calling a method — it is
/// enforced by construction. `HandoverRepository.revealDeliveryCode` is called
/// from exactly one place in this app, [_SenderCodePage], a private widget
/// that is only ever instantiated inside the sender branch and whose state is
/// unreachable from the traveller's tree. The traveller's half of this screen
/// has no method that could call it, so no future edit can accidentally wire
/// one up.
///
/// The traveller is told this plainly rather than left to wonder: the server
/// publishes `traveler_can_view_delivery_code: false`, and this screen renders
/// that fact as reassurance instead of pretending the question does not exist.
///
/// ## The 30-minute buffer
///
/// The pause between pickup and code release is what stops a parcel and its
/// delivery code changing hands in the same moment. The client renders a
/// countdown to the server's `delivery_code_available_at` and, when it
/// reaches zero, **re-asks the server**. A local timer hitting zero unlocks
/// nothing; it only invalidates the cached deal so the next answer is the
/// server's.
///
/// ## Money
///
/// Once the code has gone through, the page is "It arrived"
/// (`arrived_page.dart`). The payout and the protection window are in the
/// delivery's details.
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/format/sentences.dart';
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
import '../../domain/handover.dart';
import '../../l10n/app_localizations.dart';
import '../common/contact_support.dart';
import '../problems/problem_widgets.dart';
import 'arrived_page.dart';
import 'code_page.dart';
import 'deal_details_screen.dart';
import 'deal_parts.dart';

class DeliveryScreen extends ConsumerStatefulWidget {
  const DeliveryScreen({required this.dealId, super.key});

  final int dealId;

  @override
  ConsumerState<DeliveryScreen> createState() => _DeliveryScreenState();
}

/// Holds only what the *traveller* needs plus the shared refusal state.
///
/// There is deliberately no `RevealedCode` field and no reveal method on this
/// class. Both live in [_SenderCodePage].
class _DeliveryScreenState extends ConsumerState<DeliveryScreen> {
  final _code = TextEditingController();

  CodeAttemptOutcome? _attempt;
  String? _codeError;
  String? _blocking;
  bool _recipientConflict = false;

  /// A `delivery_code_available_at` the server attached to a refusal. Trusted
  /// over the cached deal, because it is newer.
  DateTime? _bufferUntil;

  bool _busy = false;

  /// The code just accepted, for the page that says to give the parcel.
  String? _acceptedCode;

  @override
  void dispose() {
    _code.dispose();
    super.dispose();
  }

  bool get _isLockedOut {
    final until = _attempt?.lockedUntil;
    return until != null && until.isAfter(DateTime.now());
  }

  void _refetch() {
    _bufferUntil = null;
    ref.invalidate(dealDetailProvider(widget.dealId));
  }

  // -------------------------------------------------------------------------
  // Traveller action — the only handover call this class can make
  // -------------------------------------------------------------------------

  Future<void> _submit() async {
    if (_busy || _isLockedOut) return;
    final code = _code.text.trim();
    // The button says how many are missing.
    if (code.length < handoverCodeLength) return;

    setState(() {
      _busy = true;
      _codeError = null;
      _blocking = null;
    });
    try {
      await ref
          .read(handoverRepositoryProvider)
          .submitDeliveryCode(dealId: widget.dealId, code: code);
      if (!mounted) return;
      refreshVolatileState(ref);
      _code.clear();
      setState(() {
        _acceptedCode = code.toUpperCase();
        _attempt = null;
        _codeError = null;
        _blocking = null;
      });
    } on ApiException catch (error) {
      if (!mounted) return;
      applyFailure(error);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  // -------------------------------------------------------------------------
  // Failures. Shared, because both halves meet the same refusals.
  // -------------------------------------------------------------------------

  void applyFailure(ApiException error) {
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

    if (error.code == ApiErrorCode.deliveryCodeBufferOpen) {
      // The refusal carries a fresher deadline than anything cached, so the
      // countdown re-renders from it rather than from the stale deal.
      final until = error.dateExtra('delivery_code_available_at');
      refreshVolatileState(ref);
      setState(() {
        _bufferUntil = until;
        _blocking = l.deliveryCodeBufferOpenBody;
        _codeError = null;
      });
      return;
    }

    if (error.code == ApiErrorCode.deliveryAlreadyConfirmed) {
      // No notice needed: the refreshed screen shows the confirmed state,
      // which explains itself better than a banner would.
      refreshVolatileState(ref);
      setState(() {
        _blocking = null;
        _codeError = null;
      });
      AppSnack.info(context, l.deliveryConfirmedTitle);
      return;
    }

    if (error.code == ApiErrorCode.recipientEmailUnavailable) {
      setState(() {
        _recipientConflict = true;
        _blocking = null;
      });
      return;
    }

    final blocking = switch (error.code) {
      ApiErrorCode.codeNotAvailable => l.codeNotAvailableYet,
      ApiErrorCode.deliveryCodeNotArmed => l.codeNotAvailableYet,
      ApiErrorCode.dealNotInCarriage => l.deliveryNotInCarriageBody,
      ApiErrorCode.pickupNotConfirmed => l.deliveryAwaitingTravelerBody,
      ApiErrorCode.recipientNotSet => l.recipientRequiredTravelerBody,
      _ => error.kind == ApiFailureKind.forbidden ? l.stateForbiddenBody : null,
    };

    if (blocking != null) {
      if (error.isStale) refreshVolatileState(ref);
      setState(() {
        _blocking = blocking;
        _codeError = null;
      });
      return;
    }

    AppSnack.failure(context, error);
  }

  // -------------------------------------------------------------------------
  // Navigation
  // -------------------------------------------------------------------------

  void _backToTrip(Deal deal) {
    refreshVolatileState(ref);
    context.returnToJourney(deal.journeyId);
  }

  bool _isConfirmed(Deal deal) =>
      (deal.handover?.isDeliveryConfirmed ?? false) ||
      deal.deliveryConfirmedAt != null;

  // -------------------------------------------------------------------------
  // Build
  // -------------------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    final l = L.of(context);
    final viewerId = ref.watch(accountProvider.select((a) => a?.id));
    final value = ref.watch(dealDetailProvider(widget.dealId));
    final deal = value.value;

    if (deal == null || viewerId == null) {
      return AppScaffold(
        topBar: AppTopBar(title: l.deliveryTitle, showBack: true),
        body: AsyncView<Deal>(
          value: value,
          onRetry: _refetch,
          loading: () => const Padding(
            padding: EdgeInsets.all(AppSpace.gutter),
            child: SkeletonDetail(),
          ),
          data: (_) => const SkeletonDetail(),
        ),
      );
    }

    final isSender = deal.isSender(viewerId);
    if (_isConfirmed(deal)) {
      if (_acceptedCode case final code? when !isSender) {
        return CodeAcceptedPage(
          deal: deal,
          code: code,
          onDone: () => _backToTrip(deal),
        );
      }
      return AppScaffold(
        fullBleed: true,
        body: ArrivedPage(
          deal: deal,
          isSender: isSender,
          // The delivery under this page says the same thing now, so the
          // sender goes back to their parcels.
          onDone: () => isSender ? context.goParcels() : _backToTrip(deal),
          onDetails: () => Navigator.of(context).push(
            MaterialPageRoute<void>(
              builder: (_) => DealDetailsScreen(dealId: deal.id),
            ),
          ),
        ),
      );
    }
    return isSender ? _sender(deal) : _traveler(deal);
  }

  /// Why the server would not go on, when the deal moved under the screen.
  Widget? _blockingNotice() => _blocking == null
      ? null
      : InfoNotice(
          title: L.of(context).staleTitle,
          message: _blocking!,
          tone: StatusTone.waiting,
          icon: Icons.sync_problem_rounded,
        );

  /// A plain page about the code: locked, not there yet, or in need of help.
  Widget _page(
    Deal deal, {
    required String title,
    required List<Widget> children,
    String? subtitle,
  }) {
    final notice = _blockingNotice();
    return AppScaffold(
      topBar: AppTopBar(
        title: title,
        subtitle: subtitle,
        showBack: true,
        actions: [DeliveryHelpLink(deal: deal)],
      ),
      body: ListView(
        padding: AppScrollPadding.page(context, top: AppSpace.xs),
        children: [
          if (notice != null) ...[notice, const SizedBox(height: AppSpace.lg)],
          ...children,
          const SizedBox(height: AppSpace.lg),
          AppRowCard(children: [ParcelRow(deal: deal)]),
        ],
      ),
    );
  }

  /// The instant the server releases the code. A fresh read supersedes an
  /// earlier refusal's deadline.
  DateTime? _availableAt(Deal deal) =>
      deal.handover?.deliveryCodeAvailableAt ??
      deal.deliveryCodeAvailableAt ??
      _bufferUntil;

  /// Whether the safety pause still runs. [allowed] is the server's explicit
  /// yes, which a skewed phone clock must not hide.
  bool _inBuffer(Deal deal, {required bool allowed}) {
    final availableAt = _availableAt(deal);
    return !allowed &&
        ((deal.handover?.inDeliveryCodeBuffer ?? false) ||
            (availableAt != null && availableAt.isAfter(DateTime.now())));
  }

  Widget _locked(Deal deal, String body) {
    final l = L.of(context);
    final availableAt = _availableAt(deal);
    return LockedCodePanel(
      title: availableAt == null
          ? l.deliverySafetyWaitingTitle
          : l.dealDeliveryConfirmationOpensAt(
              LocaleFormats.time(Localizations.localeOf(context), availableAt),
            ),
      body: body,
      availableAt: availableAt,
      onAvailable: availableAt == null ? null : _refetch,
      explainerTitle: l.deliveryCodeLockedWhy,
      explainerBody: l.deliveryCodeLockedWhyBody,
    );
  }

  // -------------------------------------------------------------------------
  // Sender
  // -------------------------------------------------------------------------

  Widget _sender(Deal deal) {
    final l = L.of(context);
    final title = recipientCodeTitle(l, deal);
    final canReveal = deal.handover?.canRevealDeliveryCode ?? false;

    if (_recipientConflict) {
      return _page(
        deal,
        title: title,
        children: [
          InfoNotice(
            message: l.recipientEmailConflictAfterPickup,
            tone: StatusTone.action,
            icon: Icons.mail_outline_rounded,
          ),
          const SizedBox(height: AppSpace.md),
          ContactSupportButton(dealId: deal.id),
        ],
      );
    }
    if (_inBuffer(deal, allowed: canReveal)) {
      return _page(
        deal,
        title: title,
        children: [_locked(deal, l.deliverySafetyWaitingSenderBody)],
      );
    }
    if (canReveal) {
      return _SenderCodePage(
        deal: deal,
        title: title,
        notice: _blockingNotice(),
        onFailure: applyFailure,
      );
    }
    return _page(
      deal,
      title: title,
      children: [
        AppEmptyState(
          title: l.deliveryAwaitingTitle,
          body: l.deliveryAwaitingSenderBody,
          icon: Icons.lock_clock_outlined,
        ),
      ],
    );
  }

  // -------------------------------------------------------------------------
  // Traveller — no reveal path exists here
  // -------------------------------------------------------------------------

  Widget _traveler(Deal deal) {
    final l = L.of(context);
    final locale = Localizations.localeOf(context);
    final handover = deal.handover;
    final canSubmit = handover?.canSubmitDeliveryCode ?? false;
    final lockedUntil = _attempt?.lockedUntil;
    final title = personSentence(l.codeAskFor(recipientPerson(l, deal)));
    final travelerNever = [
      // Rendered from the server's own flag rather than from a hard-coded
      // sentence, so the reassurance is the API's word and a test can assert
      // it. The flag is contractually false and there is no branch for true.
      if (!(handover?.travelerCanViewDeliveryCode ?? false))
        HintLine(
          text: l.deliveryCodeTravelerNever,
          icon: Icons.shield_outlined,
        ),
    ];

    if (_inBuffer(deal, allowed: canSubmit)) {
      return _page(
        deal,
        title: recipientCodeTitle(l, deal),
        children: [
          _locked(deal, l.deliverySafetyWaitingTravelerBody),
          const SizedBox(height: AppSpace.lg),
          ...travelerNever,
        ],
      );
    }
    if (!canSubmit) {
      return _page(
        deal,
        title: title,
        children: [
          ...travelerNever,
          AppEmptyState(
            title: l.deliveryAwaitingTitle,
            body: l.deliveryAwaitingTravelerBody,
            icon: Icons.lock_clock_outlined,
          ),
        ],
      );
    }

    final notice = _blockingNotice();
    final recipient = recipientPerson(l, deal);
    return DismissKeyboardOnTap(
      child: AppScaffold(
        topBar: AppTopBar(
          title: title,
          showBack: true,
          actions: [DeliveryHelpLink(deal: deal)],
        ),
        footer: CodeSubmitButton(
          controller: _code,
          label: l.deliveryConfirmAction,
          isLoading: _busy,
          onPressed: _isLockedOut ? null : _submit,
        ),
        body: ListView(
          padding: AppScrollPadding.pageWithFooter(context, top: AppSpace.xs),
          children: [
            if (notice != null) ...[
              notice,
              const SizedBox(height: AppSpace.lg),
            ],
            // Above the tiles, where a small phone still shows it.
            if (lockedUntil != null && _isLockedOut) ...[
              CodeLockout(
                until: lockedUntil,
                message: l.codeLockedBody(
                  LocaleFormats.time(locale, lockedUntil),
                ),
                onElapsed: () {
                  if (mounted) setState(() => _codeError = null);
                },
              ),
              const SizedBox(height: AppSpace.lg),
            ],
            InfoNotice(
              title: l.deliveryKeepParcelTitle,
              message: l.deliveryKeepParcelBody,
              tone: StatusTone.action,
              icon: Icons.back_hand_outlined,
            ),
            const SizedBox(height: AppSpace.lg),
            CodeEntryField(
              controller: _code,
              label: l.deliveryCodeLabel,
              length: handoverCodeLength,
              allowLetters: true,
              errorText: _codeError,
              attemptsRemaining: _attempt?.attemptsRemaining,
              enabled: !_busy && !_isLockedOut,
              onSubmitted: (_) => _submit(),
              compact: isKeyboardVisible(context),
            ),
            const SizedBox(height: AppSpace.lg),
            NumberedSteps(
              steps: [
                (
                  title: personSentence(l.deliveryStepCheck(recipient)),
                  body: null,
                ),
                (
                  title: personSentence(l.deliveryStepType(recipient)),
                  body: null,
                ),
                (title: l.deliveryStepGive, body: null),
              ],
            ),
            const SizedBox(height: AppSpace.lg),
            AppRowCard(children: [ParcelRow(deal: deal)]),
            const SizedBox(height: AppSpace.lg),
            ...travelerNever,
          ],
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Sender-only code page
// ---------------------------------------------------------------------------

/// The one place in this application that calls `revealDeliveryCode`.
///
/// Instantiated only from the sender branch of [DeliveryScreen], and only when
/// the server has said `can_reveal_delivery_code`. The plaintext lives in this
/// State object for as long as the sender is looking at it and is destroyed
/// with the widget — it is never lifted into a provider, a route, a snackbar
/// or a log.
class _SenderCodePage extends ConsumerStatefulWidget {
  const _SenderCodePage({
    required this.deal,
    required this.title,
    required this.onFailure,
    this.notice,
  });

  final Deal deal;
  final String title;
  final Widget? notice;
  final void Function(ApiException error) onFailure;

  @override
  ConsumerState<_SenderCodePage> createState() => _SenderCodePageState();
}

class _SenderCodePageState extends ConsumerState<_SenderCodePage> {
  RevealedCode? _revealed;
  bool _busy = false;

  @override
  void dispose() {
    _revealed = null;
    super.dispose();
  }

  Future<void> _reveal() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final code = await ref
          .read(handoverRepositoryProvider)
          .revealDeliveryCode(widget.deal.id);
      if (!mounted) return;
      setState(() => _revealed = code);
    } on ApiException catch (error) {
      if (!mounted) return;
      setState(() => _revealed = null);
      widget.onFailure(error);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _rotate() async {
    if (_busy) return;
    final l = L.of(context);

    final confirmed = await confirmAction(
      context,
      title: l.codeRotateConfirmTitle,
      body: l.codeRotateConfirmBody,
      confirmLabel: l.codeRotate,
      isDestructive: true,
    );
    if (!confirmed || !mounted) return;

    setState(() => _busy = true);
    try {
      final code = await ref
          .read(handoverRepositoryProvider)
          .rotateDeliveryCode(widget.deal.id);
      if (!mounted) return;
      refreshVolatileState(ref);
      setState(() => _revealed = code);
      AppSnack.success(context, l.codeRotated);
    } on ApiException catch (error) {
      if (!mounted) return;
      widget.onFailure(error);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = L.of(context);
    final revealed = _revealed;
    // Sender-only projection: the sender supplied these details, and the
    // traveller never receives them.
    final recipient = widget.deal.recipient;
    final sentTo = recipient?.email ?? recipient?.fullName ?? '';
    return CodePage(
      deal: widget.deal,
      pageTitle: l.deliverySenderTitle,
      title: widget.title,
      subtitle: sentTo.isEmpty
          ? l.deliveryCodeSentToRecipientUnknown
          : personSentence(l.deliveryCodeSentToRecipient(sentTo)),
      codeLabel: l.deliveryCodeLabel,
      code: revealed,
      notice: widget.notice,
      caption: l.deliverySenderExplainer,
      onCopy: () => AppSnack.info(context, l.actionCopied),
      footer: [
        if (revealed == null) ...[
          AppButton(
            label: l.deliveryCodeReveal,
            variant: AppButtonVariant.hero,
            isLoading: _busy,
            onPressed: _reveal,
          ),
          const SizedBox(height: AppSpace.md),
        ],
        CodePageWarning(
          message: l.deliveryCodeSenderWarning,
          onRotate: _busy ? null : _rotate,
        ),
      ],
    );
  }
}
