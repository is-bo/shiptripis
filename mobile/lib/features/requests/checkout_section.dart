/// Paying one payment order.
///
/// Extracted rather than repeated because every paying surface in the product
/// — the posting payment, a boost, the deal balance — is the same three
/// moments: choose a rail, leave for a hosted page, and then *wait to be told*
/// what happened. The screens around it differ; this part must not.
///
/// The one rule that shapes the whole file: **coming back from a provider is
/// not a payment.** The redirect carries no proof, the query string is not
/// consulted, and nothing here marks anything paid. After the browser opens,
/// this widget shows *Checking your payment* and re-reads
/// `GET /api/payments/orders/<ref>` until the server's own `status` settles or
/// the newest attempt dies. The live `payment.*` event usually answers first
/// (the surrounding screen re-reads on it); these re-reads are the backup, on a
/// backing-off schedule of about two minutes of the payer being back in the
/// app, after which the user is offered a manual check rather than a spinner
/// that never ends.
///
/// J7D: the in-flight, partial, failed and cancelled moments are drawn with the
/// shared [PaymentResultView], and the phase is reported to the parent through
/// [CheckoutSection.onPhaseChanged], so it can hand the whole page to the
/// result instead of leaving a stale "Remaining to pay" hero above it.
///
/// Two smaller decisions worth stating:
///
/// * No amount, currency or rate is ever sent to `checkout`. The server
///   rejects the entire request with `client_supplied_amount_rejected` if any
///   of them appear, and rightly so — the price is not the client's to state.
/// * An attempt that is still in flight is offered for *resumption*, never
///   silently replaced. The payer may explicitly start over, which the server
///   does by closing the old checkout at its provider first.
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../app/app_state.dart';
import '../../core/api/api_exception.dart';
import '../../core/api/error_codes.dart';
import '../../core/money/money.dart';
import '../../core/session/session.dart';
import '../../data/repositories.dart';
import '../../design/components/feedback.dart';
import '../../design/components/money.dart';
import '../../design/components/primitives.dart';
import '../../design/components/status.dart';
import '../../design/tokens.dart';
import '../../domain/payment.dart';
import '../../l10n/app_localizations.dart';
import '../common/payment_result.dart';
import '../guest/guest_payment_sheet.dart';

/// Where the user is in the payment, from this widget's point of view.
///
/// Only [settled] and [partial] are claims about money, and they are only ever
/// reached by reading the order back from the server.
enum CheckoutPhase {
  /// Picking a rail (or resuming one). The parent's summary belongs above it.
  choosing,

  /// Back from the provider, waiting for the server.
  confirming,

  /// The server reports the obligation paid.
  settled,

  /// The server applied a payment and something is still owed.
  partial,

  /// The provider reported the payment failed.
  failed,

  /// The checkout was abandoned or expired. Not a failure.
  cancelled;

  /// Whether the section is showing a result rather than a way to pay.
  bool get showsResult => this != choosing;
}

class CheckoutSection extends ConsumerStatefulWidget {
  const CheckoutSection({
    required this.orderReference,
    required this.onSettled,
    this.onPhaseChanged,
    this.exitAction,
    this.editAction,
    super.key,
  });

  /// The order's public reference. The only identifier the payment endpoints
  /// take.
  final String orderReference;

  /// Called once, when the server reports the order paid. The parent decides
  /// what that means — publish the request, activate the boost, fund the deal.
  final VoidCallback onSettled;

  /// Told whenever the phase changes, so the surrounding screen can drop its
  /// "what you owe" summary while a result is showing.
  final ValueChanged<CheckoutPhase>? onPhaseChanged;

  /// Where a payer can go instead of retrying — *View request* for a posting payment,
  /// *View delivery* for a Deal. Offered on failed, cancelled and partial
  /// results.
  final PaymentResultAction? exitAction;

  /// An unpaid Boost can be requoted until checkout starts.
  final PaymentResultAction? editAction;

  @override
  ConsumerState<CheckoutSection> createState() => _CheckoutSectionState();
}

class _CheckoutSectionState extends ConsumerState<CheckoutSection>
    with WidgetsBindingObserver {
  /// The backup re-reads after a hand-off, in order: quick at first, when the
  /// answer is most likely, then backing off — nine reads over about two
  /// minutes, where the J3 poll made forty. Counted rather than timed against
  /// the wall clock, so the schedule ends however the device sleeps. A webhook
  /// that has not landed by the end is not going to land in the next minute,
  /// and an endless spinner is worse than an honest "check again".
  static const pollSchedule = [
    Duration(seconds: 3),
    Duration(seconds: 3),
    Duration(seconds: 5),
    Duration(seconds: 5),
    Duration(seconds: 10),
    Duration(seconds: 10),
    Duration(seconds: 20),
    Duration(seconds: 20),
    Duration(seconds: 20),
  ];

  Timer? _poll;
  int _pollStep = 0;
  bool _pollExhausted = false;

  /// Bumped whenever the schedule is stopped or restarted. A re-read that was
  /// already in flight at that moment must not schedule the next one, or a
  /// second loop runs beside the new schedule — and outlives [dispose], since
  /// only the newest timer is cancelled there.
  int _pollGeneration = 0;

  /// Off screen — `hidden` or `paused`, typically on the provider's page. No
  /// webhook lands faster for being asked about, so the schedule waits here
  /// and is not spent before the payer is back to see the answer.
  bool _away = false;
  bool _pollDeferred = false;

  CheckoutPhase _phase = CheckoutPhase.choosing;
  PaymentProviderId? _selected;
  PaymentProviderId? _busyProvider;
  bool _checkingManually = false;

  /// A failure that belongs on this section rather than in a snackbar: the
  /// user is mid-payment and needs the reason to stay on screen.
  _CheckoutNotice? _notice;

  /// The server refused checkout because this parcel now needs proof. Sticky
  /// across order re-reads; cleared only when a different order is shown.
  bool _proofRequired = false;

  /// The last hand-off to the provider could not open. Kept apart from
  /// [_notice] because the retry is shaped by it: a valid page that the
  /// device could not open can be copied and opened elsewhere.
  bool _openFailed = false;
  String? _failedOpenUrl;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didUpdateWidget(CheckoutSection oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.orderReference == widget.orderReference) return;
    _stopPolling();
    _phase = CheckoutPhase.choosing;
    _notice = null;
    _proofRequired = false;
    _openFailed = false;
    _failedOpenUrl = null;
    _selected = null;
    _busyProvider = null;
  }

  void _setPhase(CheckoutPhase phase) {
    if (!mounted || _phase == phase) return;
    setState(() => _phase = phase);
    widget.onPhaseChanged?.call(phase);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _stopPolling();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    switch (state) {
      case AppLifecycleState.hidden:
      case AppLifecycleState.paused:
        _away = true;
        if (_poll != null) {
          _stopPolling();
          _pollDeferred = true;
        }
      case AppLifecycleState.resumed:
        final wasAway = _away;
        _away = false;
        final deferred = _pollDeferred;
        _pollDeferred = false;
        // Returning from the browser is the single most likely moment for the
        // answer to have arrived. Ask straight away rather than waiting out
        // the rest of the interval, then carry on with the schedule where it
        // paused.
        if (_phase != CheckoutPhase.confirming) return;
        final generation = _pollGeneration;
        unawaited(
          _readOrder(fresh: wasAway).then((_) {
            if (deferred &&
                mounted &&
                generation == _pollGeneration &&
                _phase == CheckoutPhase.confirming) {
              _scheduleRead();
            }
          }),
        );
      case AppLifecycleState.inactive:
      case AppLifecycleState.detached:
        break;
    }
  }

  // -------------------------------------------------------------------------
  // Polling
  // -------------------------------------------------------------------------

  void _startConfirming() {
    _stopPolling();
    setState(() {
      _pollExhausted = false;
      _pollStep = 0;
      _notice = null;
    });
    _setPhase(CheckoutPhase.confirming);
    _scheduleRead();
  }

  void _scheduleRead() {
    if (_away) {
      _pollDeferred = true;
      return;
    }
    if (_pollStep >= pollSchedule.length) {
      _stopPolling();
      if (mounted) setState(() => _pollExhausted = true);
      return;
    }
    final generation = _pollGeneration;
    _poll = Timer(pollSchedule[_pollStep++], () async {
      await _readOrder();
      if (mounted &&
          generation == _pollGeneration &&
          _phase == CheckoutPhase.confirming) {
        _scheduleRead();
      }
    });
  }

  void _stopPolling() {
    _pollGeneration++;
    _poll?.cancel();
    _poll = null;
  }

  Future<void> _readOrder({bool fresh = false}) async {
    try {
      final provider = paymentOrderProvider(widget.orderReference);
      if (fresh || !ref.read(provider).isLoading) ref.invalidate(provider);
      await ref.read(provider.future);
    } on Object {
      // The provider keeps the last confirmed order and exposes the error.
    }
  }

  void _onOrder(PaymentOrder order) {
    if (order.status.isSettled) {
      if (_phase == CheckoutPhase.settled) return;
      _stopPolling();
      _setPhase(CheckoutPhase.settled);
      widget.onSettled();
      return;
    }
    if (_phase != CheckoutPhase.confirming) return;
    if (order.checkoutState == CheckoutState.underReview ||
        !order.status.isCollectable) {
      _stopPolling();
      _setPhase(CheckoutPhase.choosing);
      return;
    }
    final latest = order.latestAttempt;
    if (latest?.status == PaymentAttemptStatus.succeeded &&
        order.hasOutstanding) {
      _stopPolling();
      _setPhase(CheckoutPhase.partial);
    } else if (order.lastAttemptFailed) {
      _stopPolling();
      _setPhase(
        latest?.status == PaymentAttemptStatus.failed
            ? CheckoutPhase.failed
            : CheckoutPhase.cancelled,
      );
    }
  }

  Future<void> _checkNow() async {
    setState(() => _checkingManually = true);
    await _readOrder(fresh: true);
    if (!mounted) return;
    setState(() {
      _checkingManually = false;
      // Give the automatic re-reads another round, since the user has told us
      // they are still waiting.
      if (_phase == CheckoutPhase.confirming) _startConfirming();
    });
  }

  // -------------------------------------------------------------------------
  // Checkout
  // -------------------------------------------------------------------------

  Future<void> _checkout(
    PaymentProviderId provider, {
    bool restart = false,
  }) async {
    // A second tap can land before the rebuild that disables the button, and
    // two taps must never open two checkouts (J7D).
    final reference = widget.orderReference;
    final current = ref.read(paymentOrderProvider(reference));
    final order = current.value;
    if (_busyProvider != null ||
        current.isLoading ||
        current.hasError ||
        order == null ||
        !order.providers.any(
          (option) => option.provider == provider && option.available,
        )) {
      return;
    }
    setState(() {
      _busyProvider = provider;
      _notice = null;
    });
    try {
      // Deliberately no amount, no currency, no rate: the server owns all
      // three and refuses the request outright if the client states them.
      final attempt = await ref
          .read(paymentRepositoryProvider)
          .checkout(reference: reference, provider: provider, restart: restart);
      if (!mounted || reference != widget.orderReference) return;
      await _open(attempt.checkoutUrl, reference);
    } on ApiException catch (error) {
      if (!mounted || reference != widget.orderReference) return;
      _handleCheckoutFailure(error);
    } finally {
      if (mounted) {
        ref.invalidate(paymentOrderProvider(reference));
        if (reference == widget.orderReference) {
          setState(() => _busyProvider = null);
        }
      }
    }
  }

  Future<void> _open(String? checkoutUrl, String reference) async {
    final uri = checkoutUrl == null ? null : Uri.tryParse(checkoutUrl);
    if (uri == null || uri.scheme != 'https' || uri.host.isEmpty) {
      setState(() {
        _openFailed = true;
        _failedOpenUrl = null;
      });
      return;
    }

    final opened = await _launch(uri);
    if (!mounted || reference != widget.orderReference) return;

    if (!opened) {
      setState(() {
        _openFailed = true;
        _failedOpenUrl = uri.toString();
      });
      return;
    }
    setState(() {
      _openFailed = false;
      _failedOpenUrl = null;
    });
    _startConfirming();
  }

  /// The provider's own page in a browser: the external app first, then a
  /// browser tab inside Wassla — never a payment form embedded in the app.
  Future<bool> _launch(Uri uri) async {
    for (final mode in const [
      LaunchMode.externalApplication,
      LaunchMode.inAppBrowserView,
    ]) {
      try {
        if (await launchUrl(uri, mode: mode)) return true;
      } on Object {
        // Try the next mode; the last one's failure is reported by _open.
      }
    }
    return false;
  }

  Future<void> _copyPaymentLink() async {
    final url = _failedOpenUrl;
    if (url == null) return;
    await Clipboard.setData(ClipboardData(text: url));
    if (!mounted) return;
    AppSnack.success(context, L.of(context).guestLinkCopied);
  }

  void _handleCheckoutFailure(ApiException error) {
    final l = L.of(context);

    if (error.code == ApiErrorCode.orderNotCollectable &&
        error.stringExtra('reason') == 'proof_required') {
      setState(() {
        _proofRequired = true;
        _notice = null;
      });
      return;
    }

    final notice = switch (error.code) {
      ApiErrorCode.providerDisabled => _CheckoutNotice(
        title: l.paymentProviderDisabled,
        body: l.paymentProviderPickAnother,
        tone: StatusTone.waiting,
      ),
      ApiErrorCode.providerNewCheckoutsDisabled => _CheckoutNotice(
        title: l.paymentProviderNewCheckoutsDisabled,
        body: l.paymentProviderPickAnother,
        tone: StatusTone.waiting,
      ),
      ApiErrorCode.providerNotConfigured => _CheckoutNotice(
        title: l.paymentProviderNotConfigured,
        body: l.paymentProviderPickAnother,
        tone: StatusTone.waiting,
      ),
      // Credentials exist and the server will not transact against them. The
      // payer can do nothing about it, so the copy must not imply they can:
      // this is not "try again", it is "use the other method".
      ApiErrorCode.providerConfigurationInvalid => _CheckoutNotice(
        title: l.paymentProviderConfigurationInvalid,
        body: l.paymentProviderPickAnother,
        tone: StatusTone.waiting,
      ),
      // A definite refusal from the provider. Distinct from "unavailable",
      // which invites a retry that would fail the same way.
      ApiErrorCode.providerCheckoutFailed => _CheckoutNotice(
        title: l.paymentCheckoutFailedTitle,
        body: l.paymentCheckoutFailedBody,
        tone: StatusTone.bad,
      ),
      ApiErrorCode.providerUnavailable => _CheckoutNotice(
        title: l.paymentProviderUnavailable,
        body: l.paymentNoProvidersBody,
        tone: StatusTone.waiting,
      ),
      ApiErrorCode.orderNotCollectable => _CheckoutNotice(
        title: l.paymentOrderClosedTitle,
        body: l.paymentOrderClosedBody,
        tone: StatusTone.neutral,
      ),
      ApiErrorCode.nothingOutstanding => _CheckoutNotice(
        title: l.paymentNothingOutstandingTitle,
        body: l.paymentNothingOutstandingBody,
        tone: StatusTone.good,
      ),
      // Someone, perhaps this payer, is already paying. Waiting is the whole
      // answer: the server never opens a second checkout beside theirs.
      ApiErrorCode.checkoutInProgress => _CheckoutNotice(
        title: l.paymentInProgressTitle,
        body: l.paymentInProgressBody,
        tone: StatusTone.waiting,
      ),
      ApiErrorCode.paymentUnderReview => _CheckoutNotice(
        title: l.paymentUnderReviewTitle,
        body: l.paymentUnderReviewBody,
        tone: StatusTone.waiting,
      ),
      _ => switch (_paymentOptionsReason(l, error.code.raw)) {
        final String reason => _CheckoutNotice(
          body: reason,
          tone: StatusTone.waiting,
        ),
        null => null,
      },
    };

    if (notice == null) {
      AppSnack.failure(context, error);
      return;
    }

    setState(() => _notice = notice);
  }

  // -------------------------------------------------------------------------
  // Build
  // -------------------------------------------------------------------------

  void _backToPayment() {
    _stopPolling();
    setState(() {
      _notice = null;
      _openFailed = false;
      _failedOpenUrl = null;
    });
    _setPhase(CheckoutPhase.choosing);
    final current = ref.read(paymentOrderProvider(widget.orderReference));
    if (current.isLoading) unawaited(_readOrder(fresh: true));
  }

  @override
  Widget build(BuildContext context) {
    final provider = paymentOrderProvider(widget.orderReference);
    final current = ref.watch(provider);
    ref.listen(provider, (_, next) {
      if (next case AsyncData(:final value) when !next.isLoading) {
        _onOrder(value);
      }
    });
    final order = current.value;
    if (order == null) {
      return current.hasError
          ? InlineFailure(error: current.error!, onRetry: _checkNow)
          : const SkeletonLines(count: 4);
    }
    final content = _buildPayment(
      context,
      order,
      refreshing: current.isLoading || current.hasError,
    );
    if (!current.hasError) return content;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        InfoNotice(message: L.of(context).paymentStatusRefreshFailed),
        AppButton(
          label: L.of(context).actionRefresh,
          variant: AppButtonVariant.tertiary,
          onPressed: current.isLoading ? null : _checkNow,
        ),
        const SizedBox(height: AppSpace.lg),
        content,
      ],
    );
  }

  Widget _buildPayment(
    BuildContext context,
    PaymentOrder order, {
    required bool refreshing,
  }) {
    final l = L.of(context);
    final locale = Localizations.localeOf(context);
    final purpose = paymentResultPurposeLabel(l, order);
    final canPayAgain = order.status.isCollectable && order.hasOutstanding;
    final retry = canPayAgain
        ? PaymentResultAction(
            label: l.actionRetry,
            icon: Icons.refresh_rounded,
            onPressed: _backToPayment,
          )
        : null;

    final phase = order.status.isSettled
        ? CheckoutPhase.settled
        : order.checkoutState == CheckoutState.underReview || !canPayAgain
        ? CheckoutPhase.choosing
        : _phase;
    return switch (phase) {
      // The parent replaces this with its own full result as soon as it has
      // re-read the order; until then, the fact the server just reported.
      CheckoutPhase.settled => PaymentResultView(
        content: PaymentResultContent(
          kind: PaymentResultKind.received,
          title: l.guestPaidTitle,
          eyebrow: purpose,
        ),
      ),
      CheckoutPhase.partial => PaymentResultView(
        content: settledPaymentResult(
          l: l,
          locale: locale,
          order: order,
          justPaid: true,
        ),
        primary: PaymentResultAction(
          label: l.payResultPayRemaining(
            paymentResultFigure(order.outstanding ?? Money.eurCents(0), locale),
          ),
          icon: Icons.lock_rounded,
          onPressed: _backToPayment,
        ),
        secondary: widget.exitAction,
      ),
      CheckoutPhase.confirming => PaymentResultView(
        content: PaymentResultContent(
          kind: _pollExhausted
              ? PaymentResultKind.stillChecking
              : PaymentResultKind.checking,
          title: _pollExhausted
              ? l.payResultStillCheckingTitle
              : l.payResultCheckingTitle,
          eyebrow: purpose,
          lead: _pollExhausted
              ? l.payResultStillCheckingBody
              : l.payResultCheckingBody,
        ),
        primary: _pollExhausted
            ? PaymentResultAction(
                label: l.paymentCheckAgain,
                icon: Icons.refresh_rounded,
                onPressed: _checkingManually ? () {} : _checkNow,
              )
            : null,
        // The payer may simply not have finished: going back offers the same
        // open session again ("Continue payment"), never a second one.
        secondary: PaymentResultAction(
          label: l.payResultBackToPayment,
          onPressed: _backToPayment,
        ),
      ),
      CheckoutPhase.failed => PaymentResultView(
        content: PaymentResultContent(
          kind: PaymentResultKind.failed,
          title: l.paymentFailedTitle,
          eyebrow: purpose,
          lead: l.paymentFailedBody,
        ),
        primary: retry,
        secondary: widget.exitAction,
      ),
      CheckoutPhase.cancelled => PaymentResultView(
        content: PaymentResultContent(
          kind: PaymentResultKind.cancelled,
          title: l.payResultCancelledTitle,
          eyebrow: purpose,
          lead: l.payResultCancelledBody,
        ),
        primary: retry,
        secondary: widget.exitAction,
      ),
      CheckoutPhase.choosing =>
        _proofRequired
            ? _proofRequiredView(context)
            : Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _buildChooser(context, order, refreshing: refreshing),
                  if (widget.editAction case final edit?
                      when canPayAgain &&
                          order.checkoutState == CheckoutState.ready &&
                          !order.isSettling)
                    AppButton(
                      label: edit.label,
                      onPressed: refreshing || _busyProvider != null
                          ? null
                          : edit.onPressed,
                      variant: AppButtonVariant.tertiary,
                    ),
                  if (canPayAgain)
                    _GuestLinkAction(order: order, refreshing: refreshing),
                ],
              ),
    };
  }

  Widget _proofRequiredView(BuildContext context) {
    final l = L.of(context);
    final exit = widget.exitAction;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        InfoNotice(
          title: l.paymentProofRequiredTitle,
          message: l.paymentProofRequiredBody,
          tone: StatusTone.waiting,
          icon: Icons.description_outlined,
        ),
        if (exit != null) ...[
          const SizedBox(height: AppSpace.lg),
          AppButton(
            label: exit.label,
            icon: exit.icon,
            variant: AppButtonVariant.secondary,
            onPressed: exit.onPressed,
          ),
        ],
      ],
    );
  }

  Widget _buildChooser(
    BuildContext context,
    PaymentOrder order, {
    required bool refreshing,
  }) {
    final l = L.of(context);
    if (!order.status.isCollectable || !order.hasOutstanding) {
      return InfoNotice(
        title: l.paymentOrderClosedTitle,
        message: l.paymentOrderClosedBody,
        icon: Icons.lock_outline_rounded,
      );
    }

    // What the next tap meets is the server's to say (G1): a rail or a
    // "continue" it would refuse is never offered.
    final state = order.checkoutState;
    final resumable = order.resumeProvider;
    if (state == CheckoutState.guestPaying) {
      // Somebody the Sender sent the link to is paying: on the provider's
      // page, or settling. That session is theirs: offering "continue your
      // payment" would send the Sender into it, and starting a fresh checkout
      // would replace it while they pay. Say what is happening.
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          InfoNotice(
            title: l.guestPayingNowTitle,
            message: l.guestPayingNowBody,
            tone: StatusTone.waiting,
            icon: Icons.hourglass_top_rounded,
          ),
          const SizedBox(height: AppSpace.lg),
          AppButton(
            label: l.paymentCheckAgain,
            icon: Icons.refresh_rounded,
            variant: AppButtonVariant.secondary,
            isLoading: _checkingManually,
            onPressed: _checkNow,
          ),
        ],
      );
    }
    if (state == CheckoutState.settling ||
        state == CheckoutState.inProgress ||
        state == CheckoutState.underReview) {
      // The Sender's own payment was made and is settling, or a checkout is
      // being opened this moment. The server answers every new checkout with
      // "a payment is under way" until then, so offering a rail would only
      // offer a refusal.
      final (title, message) = switch (state) {
        CheckoutState.underReview => (
          l.paymentUnderReviewTitle,
          l.paymentUnderReviewBody,
        ),
        CheckoutState.settling => (
          l.payResultStillCheckingTitle,
          l.payResultStillCheckingBody,
        ),
        _ => (l.paymentInProgressTitle, l.paymentInProgressBody),
      };
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          InfoNotice(
            title: title,
            message: message,
            tone: StatusTone.waiting,
            icon: Icons.hourglass_top_rounded,
          ),
          const SizedBox(height: AppSpace.lg),
          AppButton(
            label: l.paymentCheckAgain,
            icon: Icons.refresh_rounded,
            variant: AppButtonVariant.secondary,
            isLoading: _checkingManually,
            onPressed: _checkNow,
          ),
        ],
      );
    }
    if (state == CheckoutState.resumable &&
        resumable != null &&
        order.providers.any(
          (option) => option.provider == resumable && option.available,
        )) {
      // The open session is the one to finish, but it must not be a trap: a
      // payer who cannot complete it may start over on the same rail — the
      // server closes the old checkout first — or switch to another one the
      // server offers.
      final others = order.providers
          .where(
            (option) =>
                option.available &&
                option.provider != PaymentProviderId.unknown &&
                option.provider != resumable,
          )
          .toList(growable: false);
      final busy = _busyProvider != null;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (_notice != null) ...[
            _notice!.build(context),
            const SizedBox(height: AppSpace.lg),
          ],
          InfoNotice(
            title: _openFailed
                ? l.paymentOpenFailedTitle
                : l.paymentWaitingTitle,
            message: _openFailed
                ? l.paymentOpenFailedBody
                : l.paymentWaitingBody,
            tone: _openFailed ? StatusTone.bad : StatusTone.waiting,
            icon: _openFailed
                ? Icons.error_outline_rounded
                : Icons.open_in_new_rounded,
          ),
          const SizedBox(height: AppSpace.lg),
          AppButton(
            label: _openFailed ? l.actionRetry : l.paymentContinueAction,
            icon: _openFailed
                ? Icons.refresh_rounded
                : Icons.open_in_new_rounded,
            isLoading: busy,
            onPressed: refreshing || busy ? null : () => _checkout(resumable),
          ),
          const SizedBox(height: AppSpace.sm),
          AppButton(
            label: l.paymentStartOver,
            variant: AppButtonVariant.secondary,
            isLoading: busy,
            onPressed: refreshing || busy
                ? null
                : () => _checkout(resumable, restart: true),
          ),
          if (_openFailed && _failedOpenUrl != null) ...[
            const SizedBox(height: AppSpace.sm),
            AppButton(
              label: l.paymentCopyLink,
              variant: AppButtonVariant.tertiary,
              onPressed: _copyPaymentLink,
            ),
          ],
          const SizedBox(height: AppSpace.sm),
          AppButton(
            label: l.paymentCheckAgain,
            variant: AppButtonVariant.tertiary,
            isLoading: _checkingManually,
            onPressed: _checkNow,
          ),
          if (others.isNotEmpty) ...[
            const SizedBox(height: AppSpace.lg),
            SectionHeader(title: l.paymentPayAnotherWay),
            for (final option in others) ...[
              _ProviderTile(
                option: option,
                isSelected: false,
                onSelect: () => _checkout(option.provider),
              ),
              const SizedBox(height: AppSpace.md),
            ],
          ],
        ],
      );
    }

    return _providerList(context, order, refreshing: refreshing);
  }

  Widget _providerList(
    BuildContext context,
    PaymentOrder order, {
    required bool refreshing,
  }) {
    final l = L.of(context);

    // `mock` is already stripped by the model; `unknown` is a rail this build
    // does not know how to name, and an unnamed payment button is not one we
    // are willing to show.
    final options = order.providers
        .where((p) => p.provider != PaymentProviderId.unknown)
        .toList(growable: false);

    final Widget? openFailure = _openFailed
        ? InfoNotice(
            title: l.paymentOpenFailedTitle,
            message: l.paymentOpenFailedBody,
            tone: StatusTone.bad,
            icon: Icons.error_outline_rounded,
          )
        : null;

    if (options.where((p) => p.available).isEmpty) {
      final reason =
          _paymentOptionsReason(l, order.paymentOptionsReason) ??
          l.paymentNoProvidersBody;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (openFailure != null) ...[
            openFailure,
            const SizedBox(height: AppSpace.lg),
          ],
          if (_notice != null && _notice!.body != reason) ...[
            _notice!.build(context),
            const SizedBox(height: AppSpace.lg),
          ],
          AppEmptyState(
            title: l.paymentNoProvidersTitle,
            body: reason,
            icon: Icons.credit_card_off_rounded,
            compact: true,
            actionLabel: l.actionRefresh,
            onAction: _checkNow,
          ),
        ],
      );
    }

    final locale = Localizations.localeOf(context);
    // Selection is resolved against the rails that are usable *now*. A rail
    // chosen a moment ago can have become unavailable — a failed checkout
    // re-reads the list — and keeping that stale choice would put an amount on
    // the button for a rail the server has already refused, then fail at the
    // tap. There is at least one usable rail here: the empty state above
    // returns before this point when there is not.
    final usable = options.where((p) => p.available).toList(growable: false);
    final chosen = usable.firstWhere(
      (p) => p.provider == _selected,
      orElse: () => usable.first,
    );
    final selected = chosen.provider;

    // What *this* rail will take, in the currency it settles in. Never the
    // order's euro figure dressed up as the selected rail's charge: a "Pay
    // €37.50" button under a rail that debits dinars is exactly the confusion
    // this screen is being repaired for.
    final railCharge = chosen.settlementAmount;

    final canonical = chosen.canonicalAmount;
    final rate = chosen.eurDzdRate;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (openFailure != null) ...[
          openFailure,
          const SizedBox(height: AppSpace.lg),
        ],
        if (_notice != null) ...[
          _notice!.build(context),
          const SizedBox(height: AppSpace.lg),
        ],
        SectionHeader(title: l.paymentChooseProvider),
        for (final option in options) ...[
          _ProviderTile(
            option: option,
            isSelected: option.provider == selected,
            onSelect: option.available
                ? () => setState(() => _selected = option.provider)
                : null,
          ),
          const SizedBox(height: AppSpace.md),
        ],

        if (chosen.chargesForeignCurrency &&
            canonical != null &&
            railCharge != null &&
            rate != null) ...[
          const SizedBox(height: AppSpace.sm),
          ProviderConversion(
            canonical: canonical,
            charged: railCharge,
            canonicalLabel: l.moneyYouPay,
            chargedLabel: l.moneyAmountCharged,
            // The rate is the server's own six-decimal string. Reformatting it
            // here would be inventing a number the server did not publish.
            rateLabel: l.moneyExchangeRate(dzdRateEquation(context, rate)),
            footnote: l.moneyChargedInDinars,
          ),
          const SizedBox(height: AppSpace.lg),
        ],

        const SizedBox(height: AppSpace.sm),
        AppButton(
          // The rail is named on the button, and so is the amount that rail
          // will actually charge. There is no currency for the payer to pick:
          // Stripe settles in euros and Chargily in dinars, the server decides
          // both, and the pairing is not the client's to invent.
          label: railCharge == null
              ? l.actionContinue
              : l.paymentPayWith(
                  railCharge.format(locale),
                  _providerName(l, chosen.provider),
                ),
          icon: Icons.lock_rounded,
          isLoading: _busyProvider != null,
          semanticHint: l.paymentOpeningProvider,
          onPressed: refreshing ? null : () => _checkout(selected),
        ),
        const SizedBox(height: AppSpace.md),
        Text(
          l.paymentRedirectNotProof,
          style: Theme.of(
            context,
          ).textTheme.bodySmall?.copyWith(color: context.colors.textTertiary),
        ),
      ],
    );
  }
}

class _GuestLinkAction extends ConsumerWidget {
  const _GuestLinkAction({required this.order, required this.refreshing});

  final PaymentOrder order;
  final bool refreshing;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final session = ref.watch(accountSessionProvider);
    if (session == null) return const SizedBox.shrink();
    final availability = guestLinkAvailabilityProvider((
      order: order,
      session: session,
    ));
    final current = ref.watch(availability);
    final link = current.asData?.value;
    if (link == null) return const SizedBox.shrink();
    final canShare =
        link.canCreate &&
        order.providers.any(
          (option) => option.available && option.supportsGuestPayment,
        );
    final hasLink = switch (link.state) {
      GuestLinkState.active ||
      GuestLinkState.expired ||
      GuestLinkState.revoked => true,
      _ => false,
    };
    if (!canShare && !hasLink) return const SizedBox.shrink();
    final l = L.of(context);
    return Padding(
      padding: const EdgeInsets.only(top: AppSpace.sm),
      child: Center(
        child: AppButton(
          label: canShare ? l.guestPaymentTitle : l.guestManagePaymentLink,
          icon: Icons.people_outline_rounded,
          variant: AppButtonVariant.tertiary,
          expand: false,
          onPressed: refreshing
              ? null
              : () async {
                  await GuestPaymentSheet.show(
                    context,
                    order: order,
                    allowSharing: canShare,
                  );
                  if (context.mounted) ref.invalidate(availability);
                },
        ),
      ),
    );
  }
}

String? _paymentOptionsReason(L l, String? code) => switch (code) {
  'payout_preference_required' => l.paymentPayoutPreferenceRequired,
  'payout_profiles_disabled' => l.paymentPayoutProfilesDisabled,
  'payment_currency_not_accepted' => l.paymentCurrencyNotAccepted,
  'funding_route_unavailable' => l.paymentFundingRouteUnavailable,
  'amount_below_provider_minimum' => l.paymentProviderAmountTooSmall,
  'provider_configuration_invalid' => l.paymentProviderConfigurationInvalid,
  'payment_unavailable' => l.paymentNoProvidersBody,
  _ => null,
};

// ---------------------------------------------------------------------------
// Pieces
// ---------------------------------------------------------------------------

@immutable
class _CheckoutNotice {
  const _CheckoutNotice({required this.body, required this.tone, this.title});

  final String? title;
  final String body;
  final StatusTone tone;

  Widget build(BuildContext context) => InfoNotice(
    title: title,
    message: body,
    tone: tone,
    icon: tone == StatusTone.good
        ? Icons.check_circle_outline_rounded
        : Icons.error_outline_rounded,
  );
}

/// The display name of a rail.
///
/// Providers are named, not described by payment type. Two rows reading "Card"
/// and "Chargily" invite exactly one misreading — that the first is a method
/// and the second a currency — and that misreading is what put a dinar figure
/// on a screen whose selected rail settles in euros.
String _providerName(L l, PaymentProviderId provider) => switch (provider) {
  PaymentProviderId.stripe => l.paymentProviderStripe,
  PaymentProviderId.chargily => l.paymentProviderChargily,
  PaymentProviderId.mock || PaymentProviderId.unknown => l.stateUnexpectedTitle,
};

/// One payment rail, showing what that rail will charge.
///
/// The amount is the point. A rail with no figure of its own reads as a way of
/// paying one screen-level price, so a payer has no way to see that choosing
/// the other row changes the currency leaving their account. Every figure here
/// is the server's; nothing on this tile is derived, converted or rounded.
class _ProviderTile extends StatelessWidget {
  const _ProviderTile({
    required this.option,
    required this.isSelected,
    required this.onSelect,
  });

  final ProviderOption option;
  final bool isSelected;

  /// Null for a rail that cannot be used right now. The tile still renders,
  /// with the reason — a payment method that silently vanishes reads as a bug.
  final VoidCallback? onSelect;

  @override
  Widget build(BuildContext context) {
    final l = L.of(context);
    final c = context.colors;
    final text = Theme.of(context).textTheme;
    final locale = Localizations.localeOf(context);
    final enabled = onSelect != null;

    final name = _providerName(l, option.provider);
    final charge = enabled ? option.settlementAmount : null;

    final subtitle = enabled
        ? switch (option.provider) {
            PaymentProviderId.stripe => l.paymentProviderStripeSubtitle,
            PaymentProviderId.chargily => l.paymentProviderChargilySubtitle,
            PaymentProviderId.mock ||
            PaymentProviderId.unknown => l.stateUnexpectedBody,
          }
        : _reasonCopy(l, option.unavailableReason);

    // A dinar rail states the euro obligation it stands for and the rate that
    // produced it. A euro rail says nothing extra: its charge and the
    // obligation are one number, and repeating it would imply they might not
    // be.
    final rate = option.eurDzdRate;
    final equivalence = <String>[
      if (option.showsCanonicalEquivalent)
        l.paymentRailEquivalent(option.canonicalAmount!.format(locale)),
      if (rate != null && rate.isNotEmpty) l.paymentRailRate(rate),
    ].join(' · ');

    return Semantics(
      button: true,
      enabled: enabled,
      selected: isSelected,
      label: charge == null
          ? name
          : l.a11yPaymentRailCharge(name, charge.format(locale)),
      hint: equivalence.isEmpty ? subtitle : '$subtitle. $equivalence',
      onTap: enabled ? onSelect : null,
      child: ExcludeSemantics(
        child: AppCard(
          onTap: onSelect,
          accent: isSelected && enabled ? StatusTone.progress : null,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.only(top: AppSpace.xs),
                child: Icon(
                  option.provider == PaymentProviderId.chargily
                      ? Icons.account_balance_rounded
                      : Icons.credit_card_rounded,
                  size: AppIconSize.large,
                  color: enabled ? c.textSecondary : c.textTertiary,
                ),
              ),
              const SizedBox(width: AppSpace.lg),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SizedBox(
                      width: double.infinity,
                      child: Wrap(
                        alignment: WrapAlignment.spaceBetween,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        spacing: AppSpace.sm,
                        runSpacing: AppSpace.xs,
                        children: [
                          Text(
                            name,
                            style: text.titleSmall?.copyWith(
                              color: enabled ? c.textPrimary : c.textTertiary,
                            ),
                          ),
                          if (charge != null)
                            FittedBox(
                              fit: BoxFit.scaleDown,
                              alignment: AlignmentDirectional.centerEnd,
                              child: MoneyText(
                                charge,
                                style: text.titleSmall?.copyWith(
                                  color: c.textPrimary,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                    const SizedBox(height: AppSpace.xs),
                    Text(
                      subtitle,
                      style: text.bodySmall?.copyWith(
                        color: enabled ? c.textSecondary : c.textTertiary,
                      ),
                    ),
                    if (enabled && equivalence.isNotEmpty) ...[
                      const SizedBox(height: AppSpace.xs),
                      Text(
                        equivalence,
                        style: text.bodySmall?.copyWith(color: c.textTertiary),
                      ),
                    ],
                    if (enabled && option.rateIsIndicative) ...[
                      const SizedBox(height: AppSpace.xs),
                      Text(
                        l.paymentRailRateLocked,
                        style: text.labelSmall?.copyWith(color: c.textTertiary),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(width: AppSpace.md),
              Padding(
                padding: const EdgeInsets.only(top: AppSpace.xs),
                child: enabled
                    ? Icon(
                        isSelected
                            ? Icons.radio_button_checked_rounded
                            : Icons.radio_button_unchecked_rounded,
                        size: AppIconSize.medium,
                        color: isSelected ? c.brandInk : c.hairlineStrong,
                      )
                    : Icon(
                        Icons.block_rounded,
                        size: AppIconSize.medium,
                        color: c.textTertiary,
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// `unavailable_reason` is a machine token, not a sentence. It is mapped,
  /// never rendered.
  static String _reasonCopy(L l, String reason) => switch (reason) {
    'provider_not_configured' => l.paymentProviderNotConfigured,
    'disabled_by_policy' => l.paymentProviderDisabled,
    'new_checkouts_disabled' => l.paymentProviderNewCheckoutsDisabled,
    // A rail the operator switched on whose configuration the server will not
    // transact against. Deliberately not "switched off": nobody switched it
    // off, and saying so would send anyone chasing it to the wrong control.
    'provider_configuration_invalid' => l.paymentProviderConfigurationInvalid,
    'amount_below_provider_minimum' => l.paymentProviderAmountTooSmall,
    _ => l.paymentProviderUnavailable,
  };
}

/// The euro amount as plain digits for an [AppAmountField].
///
/// Not [Money.format]: that inserts a currency symbol and locale grouping
/// separators, and a grouped `1,234.50` is unparseable by the same field's
/// own reader. This is a unit conversion on an integer, the exact inverse of
/// `AppAmountField.centsOf`, and it is not arithmetic on a price.
String amountFieldText(Money amount) {
  if (amount.exponent != 2) return '${amount.minorUnits}';
  final units = amount.minorUnits ~/ 100;
  final cents = (amount.minorUnits % 100).toString().padLeft(2, '0');
  return '$units.$cents';
}
