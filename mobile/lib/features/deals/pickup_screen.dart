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
import '../../design/identity.dart';
import '../../design/layout/app_scaffold.dart';
import '../../design/tokens.dart';
import '../../domain/deal.dart';
import '../../domain/handover.dart';
import '../../domain/parcel_catalogue.dart';
import '../../l10n/app_localizations.dart';
import '../common/formatters.dart';
import '../common/parcel_photo.dart';
import '../problems/problem_widgets.dart';
import '../requests/product_lines.dart';
import '../requests/request_labels.dart';
import 'code_page.dart';
import 'deal_parts.dart';
import 'pickup_difference.dart';

class PickupScreen extends ConsumerStatefulWidget {
  const PickupScreen({required this.dealId, super.key});

  final int dealId;

  @override
  ConsumerState<PickupScreen> createState() => _PickupScreenState();
}

class _PickupScreenState extends ConsumerState<PickupScreen> {
  final _code = TextEditingController();

  /// The traveler has looked at the parcel and says it is the one described.
  bool _checked = false;

  /// The different parcel just sent to the sender, until the delivery is read
  /// again: the comparison never flashes back in between.
  PickupDifference? _sent;

  /// The sender declined the traveler's different parcel photo on this visit.
  bool _senderDeclined = false;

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

  /// The sender's yes opens the code at once; the server still decides.
  Future<void> _afterDifferenceConfirmed() async {
    await _reveal(allowed: true);
    if (mounted) refreshVolatileState(ref);
  }

  // -------------------------------------------------------------------------
  // Traveller action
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
          .submitPickupCode(dealId: widget.dealId, code: code);
      if (!mounted) return;
      refreshVolatileState(ref);
      _code.clear();
      setState(() {
        _attempt = null;
        _codeError = null;
        _blocking = null;
      });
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
      ApiErrorCode.pickupDifferenceWaiting => l.confirmDifferenceClosedRefresh,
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
    final viewerId = ref.watch(accountProvider.select((a) => a?.id));
    ref.listen(dealDetailProvider(widget.dealId), (prev, next) {
      final handover = next.value?.handover;
      if (next.isLoading || next.hasError || handover == null) return;
      // A new photo replaces whatever the sender was shown or answered.
      final asksAgain =
          handover.canAnswerDifference &&
          handover.difference?.id != prev?.value?.handover?.difference?.id;
      if (_sent == null && !asksAgain) return;
      setState(() {
        _sent = null;
        if (asksAgain) {
          _senderDeclined = false;
          _revealed = null;
        }
      });
    });
    final value = ref.watch(dealDetailProvider(widget.dealId));
    final deal = value.value;

    if (deal == null || viewerId == null) {
      return AppScaffold(
        topBar: AppTopBar(title: l.pickupTitle, showBack: true),
        body: AsyncView<Deal>(
          value: value,
          onRetry: () => ref.invalidate(dealDetailProvider(widget.dealId)),
          loading: () => const Padding(
            padding: EdgeInsets.all(AppSpace.gutter),
            child: SkeletonDetail(),
          ),
          data: (_) => const SkeletonDetail(),
        ),
      );
    }

    final confirmed = _isConfirmed(deal);
    final handover = deal.handover;
    if (deal.isSender(viewerId)) {
      if (confirmed) return _handedOver(deal);
      if (_revealed != null) {
        return _showCode(
          deal,
          canReveal: handover?.canRevealPickupCode ?? false,
        );
      }
      if (_senderDeclined) return _senderDeclinedView(deal);
      if ((handover?.canAnswerDifference ?? false) &&
          handover?.difference != null) {
        return SenderConfirmDifference(
          deal: deal,
          difference: handover!.difference!,
          onConfirmed: _afterDifferenceConfirmed,
          onDeclined: () => setState(() => _senderDeclined = true),
        );
      }
      // The reveal is gated on both facts, and the same expression feeds the
      // button and the action it calls.
      final canReveal = handover?.canRevealPickupCode ?? false;
      return canReveal
          ? _showCode(deal, canReveal: canReveal)
          : _notYet(deal, isSender: true);
    }
    if (confirmed) return _collected(deal);
    final difference = _sent ?? handover?.difference;
    if (difference != null && difference.isWaiting) {
      return TravelerWaitingDifference(deal: deal, difference: difference);
    }
    if (!(handover?.canSubmitPickupCode ?? false)) {
      return _notYet(deal, isSender: false);
    }
    final settled = difference?.isConfirmed ?? false;
    return _checked || settled
        ? _typeCode(deal, canPopBack: settled)
        : _check(deal);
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

  Widget _notYet(Deal deal, {required bool isSender}) {
    final l = L.of(context);
    final recorded = deal.recipient?.recorded ?? false;
    final needsRecipient =
        isSender && deal.status == DealStatus.funded && !recorded;
    final notice = _blockingNotice();
    return AppScaffold(
      topBar: AppTopBar(
        title: l.pickupTitle,
        showBack: true,
        actions: [DeliveryHelpLink(deal: deal)],
      ),
      body: ListView(
        padding: AppScrollPadding.page(context, top: AppSpace.xs),
        children: [
          AppRowCard(children: [ParcelRow(deal: deal)]),
          if (notice != null) ...[const SizedBox(height: AppSpace.lg), notice],
          AppEmptyState(
            title: l.pickupAwaitingTitle,
            body: needsRecipient
                ? l.recipientRequiredBody
                : isSender
                ? l.pickupAwaitingSenderBody
                : recorded
                ? l.pickupAwaitingTravelerBody
                : l.recipientRequiredTravelerBody,
            icon: needsRecipient
                ? Icons.person_add_alt_rounded
                : Icons.inventory_2_outlined,
            actionLabel: needsRecipient ? l.dealActionRecipient : null,
            onAction: needsRecipient
                ? () => context.openRecipient(deal.id)
                : null,
          ),
        ],
      ),
    );
  }

  // -------------------------------------------------------------------------
  // Sender
  // -------------------------------------------------------------------------

  Widget _showCode(Deal deal, {required bool canReveal}) {
    final l = L.of(context);
    final name = otherPerson(l, deal, isSender: true);
    final revealed = _revealed;
    return CodePage(
      deal: deal,
      pageTitle: l.pickupTitle,
      title: personSentence(l.pickupShowTo(name)),
      subtitle: l.pickupSenderInstruction(name),
      codeLabel: l.pickupCodeLabel,
      code: revealed,
      notice: _blockingNotice(),
      caption: revealed == null ? null : asSentence(l.pickupTurnsGreen(name)),
      footer: [
        if (revealed == null)
          AppButton(
            label: l.pickupSenderReveal,
            variant: AppButtonVariant.hero,
            isLoading: _busy,
            onPressed: () => _reveal(allowed: canReveal),
          )
        else
          // A code sent by message is a code that confirms a pickup that
          // never happened.
          CodePageWarning(
            message: l.pickupSenderWarning,
            onRotate: _busy || !canReveal
                ? null
                : () => _rotate(allowed: canReveal),
          ),
      ],
    );
  }

  Widget _senderDeclinedView(Deal deal) {
    final l = L.of(context);
    final name = otherPerson(l, deal, isSender: true);
    final canReveal = deal.handover?.canRevealPickupCode ?? false;
    final canCancel = deal.cancellation?.allowed ?? false;
    return AppScaffold(
      topBar: AppTopBar(
        title: personSentence(l.confirmDifferenceDeclinedTitle(name)),
        subtitle: l.confirmDifferenceDeclinedBody,
        showBack: true,
        actions: [DeliveryHelpLink(deal: deal)],
      ),
      footer: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (canReveal)
            AppButton(
              label: l.pickupSenderReveal,
              onPressed: () => setState(() => _senderDeclined = false),
            )
          else
            AppButton(
              label: l.handoverViewDeliveryAction,
              onPressed: () => _viewDelivery(deal),
            ),
          if (canCancel) ...[
            const SizedBox(height: AppSpace.sm),
            AppButton(
              label: l.refusedCancelDelivery,
              variant: AppButtonVariant.destructive,
              onPressed: () => context.openCancel(deal.id),
            ),
          ],
        ],
      ),
      body: ListView(
        padding: AppScrollPadding.pageWithFooter(context, top: AppSpace.xs),
        children: [
          AppRowCard(children: [ParcelRow(deal: deal)]),
        ],
      ),
    );
  }

  Widget _handedOver(Deal deal) {
    final l = L.of(context);
    final locale = Localizations.localeOf(context);
    final name = otherPerson(l, deal, isSender: true);
    final at = deal.handover?.pickupConfirmedAt ?? deal.pickupConfirmedAt;
    final now = deal.serverTime ?? DateTime.now();
    final time = at == null ? '' : LocaleFormats.time(locale, at);
    return CodePage(
      deal: deal,
      pageTitle: l.pickupTitle,
      title: asSentence(l.wayHasParcel(name)),
      subtitle: at == null
          ? l.pickupConfirmedTitle
          : isSameDay(at, now)
          ? l.pickupDoneToday(time)
          : l.pickupDoneOn(LocaleFormats.dayMonth(locale, at), time),
      codeLabel: l.pickupCodeLabel,
      code: _revealed,
      accepted: true,
      caption: l.pickupCollectedSenderBody,
      footer: [
        AppButton(
          label: l.pickupFollowTrip,
          variant: AppButtonVariant.hero,
          onPressed: () => _viewDelivery(deal),
        ),
      ],
    );
  }

  // -------------------------------------------------------------------------
  // Traveller
  // -------------------------------------------------------------------------

  /// Look first, then the code: once it is typed the parcel is theirs to
  /// answer for.
  Widget _check(Deal deal) {
    final l = L.of(context);
    final locale = Localizations.localeOf(context);
    final text = Theme.of(context).textTheme;
    final c = context.colors;
    final parcel = deal.parcel;
    final products = parcel?.products ?? const <ParcelProduct>[];
    final name = otherPerson(l, deal, isSender: false);
    final declined = deal.handover?.difference?.isDeclined ?? false;
    final notice =
        _blockingNotice() ??
        (declined
            ? InfoNotice(
                message: personSentence(l.differenceDeclinedNotice(name)),
                tone: StatusTone.action,
                icon: Icons.info_outline_rounded,
              )
            : null);
    var items = 0;
    for (final product in products) {
      items += product.quantity;
    }
    final facts = [
      if (items > 0) ('$items', l.collectItems(items)),
      if (parcel?.weightKg case final kg?)
        (formatWeight(context, kg), l.collectWeight),
    ];
    final about = l.collectBody(otherPerson(l, deal, isSender: false));
    final footer = Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        AppButton(
          label: l.collectYes,
          onPressed: () => setState(() => _checked = true),
        ),
        const SizedBox(height: AppSpace.md),
        DifferentParcelAction(
          deal: deal,
          onSent: (sent) => setState(() => _sent = sent),
        ),
      ],
    );
    final figures = facts.isEmpty
        ? null
        : Row(
            children: [
              for (final (value, label) in facts)
                Expanded(
                  child: MergeSemantics(
                    child: Column(
                      children: [
                        Text(value, style: text.titleMedium),
                        Text(
                          label,
                          style: text.bodySmall?.copyWith(
                            color: c.textSecondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
            ],
          );
    final description = products.length != 1
        ? null
        : Text(
            [
              productSnapshotLabel(locale, products.single),
              products.single.description ?? '',
            ].where((words) => words.isNotEmpty).join('. '),
            style: text.bodyMedium,
          );
    final several = products.length < 2
        ? null
        : AppCard(child: ProductLines(products: products));

    // The photo the sender posted is what the parcel is compared with. The
    // delivery does not name it, so it comes from the request.
    final requestId = deal.deliveryRequestId;
    final request = requestId == null
        ? null
        : ref.watch(requestDetailProvider(requestId));
    final photoId = request?.value?.itemPhotoMediaId;
    if (requestId != null &&
        (photoId != null ||
            (request!.isLoading && !request.hasValue && !request.hasError))) {
      final screen = MediaQuery.sizeOf(context).height;
      return AppScaffold(
        fullBleed: true,
        extendBodyBehindTopBar: true,
        topBar: AppTopBar(
          title: l.collectTitle,
          showBack: true,
          showTitle: false,
          foreground: c.onBrand,
          leading: const PhotoBackButton(),
          actions: [
            OnPhoto(
              ground: c.surface,
              child: AppIconButton(
                icon: Icons.support_agent_rounded,
                label: l.dealHavingProblem,
                tone: c.info,
                onPressed: () => showDeliveryHelp(context, deal),
              ),
            ),
          ],
        ),
        footer: footer,
        body: ListView(
          padding: EdgeInsets.zero,
          children: [
            ParcelPhotoHead(
              requestId: requestId,
              mediaId: photoId,
              height: (screen * 0.4).clamp(140, 320),
              showFailure: true,
              overlay: PositionedDirectional(
                start: AppSpace.gutter,
                end: AppSpace.gutter,
                bottom: AppSpace.md,
                child: Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: StatusPill(
                    label: asSentence(
                      l.collectPhotoFrom(otherPerson(l, deal, isSender: false)),
                    ),
                    tone: StatusTone.good,
                    icon: Icons.photo_camera_outlined,
                    compact: true,
                  ),
                ),
              ),
            ),
            Padding(
              padding: AppScrollPadding.pageWithFooter(context),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (notice != null) ...[
                    notice,
                    const SizedBox(height: AppSpace.lg),
                  ],
                  Semantics(
                    header: true,
                    child: Text(l.collectTitle, style: text.headlineLarge),
                  ),
                  const SizedBox(height: AppSpace.xs),
                  Text(
                    about,
                    style: text.bodyLarge?.copyWith(color: c.textSecondary),
                  ),
                  if (figures != null) ...[
                    const SizedBox(height: AppSpace.lg),
                    figures,
                  ],
                  if (description != null) ...[
                    const SizedBox(height: AppSpace.lg),
                    description,
                  ],
                  if (several != null) ...[
                    const SizedBox(height: AppSpace.lg),
                    several,
                  ],
                  const SizedBox(height: AppSpace.lg),
                  HintLine(
                    text: l.collectPhotoProtects,
                    icon: Icons.shield_outlined,
                    color: c.success,
                  ),
                ],
              ),
            ),
          ],
        ),
      );
    }
    return AppScaffold(
      topBar: AppTopBar(
        title: l.collectTitle,
        subtitle: about,
        showBack: true,
        actions: [DeliveryHelpLink(deal: deal)],
      ),
      footer: footer,
      body: ListView(
        padding: AppScrollPadding.pageWithFooter(context, top: AppSpace.xs),
        children: [
          if (notice != null) ...[notice, const SizedBox(height: AppSpace.lg)],
          AppCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                ParcelRow(deal: deal),
                if (description != null)
                  Padding(
                    padding: const EdgeInsets.only(bottom: AppSpace.md),
                    child: description,
                  ),
                if (figures != null) ...[
                  const Divider(),
                  const SizedBox(height: AppSpace.md),
                  figures,
                ],
              ],
            ),
          ),
          if (several != null) ...[
            const SizedBox(height: AppSpace.lg),
            several,
          ],
        ],
      ),
    );
  }

  Widget _typeCode(Deal deal, {required bool canPopBack}) {
    final l = L.of(context);
    final locale = Localizations.localeOf(context);
    final name = otherPerson(l, deal, isSender: false);
    final notice = _blockingNotice();
    final lockedUntil = _attempt?.lockedUntil;
    // Back returns to the parcel check unless a confirmed difference already
    // settled it, in which case Back leaves pickup.
    return PopScope(
      canPop: canPopBack,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) setState(() => _checked = false);
      },
      child: DismissKeyboardOnTap(
        child: AppScaffold(
          topBar: AppTopBar(
            title: personSentence(l.codeAskFor(name)),
            subtitle: asSentence(l.pickupTravelerInstruction(name)),
            showBack: true,
            actions: [DeliveryHelpLink(deal: deal)],
          ),
          footer: CodeSubmitButton(
            controller: _code,
            label: l.pickupConfirmAction,
            isLoading: _busy,
            onPressed: _isLockedOut ? null : _submit,
          ),
          body: ListView(
            padding: AppScrollPadding.pageWithFooter(context),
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
              CodeEntryField(
                controller: _code,
                label: l.pickupCodeLabel,
                length: handoverCodeLength,
                allowLetters: true,
                errorText: _codeError,
                attemptsRemaining: _attempt?.attemptsRemaining,
                enabled: !_busy && !_isLockedOut,
                onSubmitted: (_) => _submit(),
                compact: isKeyboardVisible(context),
              ),
              const SizedBox(height: AppSpace.xxl),
              AppRowCard(children: [ParcelRow(deal: deal)]),
            ],
          ),
        ),
      ),
    );
  }

  Widget _collected(Deal deal) {
    final l = L.of(context);
    final locale = Localizations.localeOf(context);
    final text = Theme.of(context).textTheme;
    final quiet = text.bodyLarge?.copyWith(color: context.colors.textSecondary);
    final opensAt =
        deal.handover?.deliveryCodeAvailableAt ?? deal.deliveryCodeAvailableAt;
    return AppScaffold(
      topBar: AppTopBar(title: l.pickupTitle, showBack: true, showTitle: false),
      footer: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          AppButton(
            label: l.handoverBackToTripAction,
            onPressed: () => _backToTrip(deal),
          ),
          const SizedBox(height: AppSpace.xs),
          AppButton(
            label: l.handoverViewDeliveryAction,
            variant: AppButtonVariant.tertiary,
            onPressed: () => _viewDelivery(deal),
          ),
        ],
      ),
      body: ListView(
        padding: AppScrollPadding.pageWithFooter(context),
        children: [
          const Center(child: DoneMark()),
          const SizedBox(height: AppSpace.xxl),
          Semantics(
            header: true,
            liveRegion: true,
            child: Text(
              l.pickupCollectedTitle,
              textAlign: TextAlign.center,
              style: text.displaySmall,
            ),
          ),
          const SizedBox(height: AppSpace.sm),
          Text(
            l.pickupCollectedTravelerBody,
            textAlign: TextAlign.center,
            style: quiet,
          ),
          if (opensAt != null) ...[
            const SizedBox(height: AppSpace.sm),
            Text(
              l.pickupCollectedDeliveryFrom(
                LocaleFormats.time(locale, opensAt),
              ),
              textAlign: TextAlign.center,
              style: quiet,
            ),
          ],
          const SizedBox(height: AppSpace.xxl),
          AppRowCard(children: [ParcelRow(deal: deal)]),
        ],
      ),
    );
  }
}
