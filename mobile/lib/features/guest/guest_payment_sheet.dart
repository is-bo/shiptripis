/// "Someone else pays" — the Sender's side of a guest payment.
///
/// One job: put a secure link to pay *this* obligation into the hands of
/// someone the Sender trusts, and say plainly what state that link is in.
///
/// ## What the page reads, and what it never does
///
/// Opening the page **reads** the link (`GET .../guest-link`); it never issues
/// one. The server can show the live link again, so the link a relative is
/// already holding keeps working however many times the Sender looks at it.
/// Only two things issue a link: the very first open, when there has never been
/// one (tapping the entry point *is* the request), and an explicit "Make a new
/// link" / "Create a new payment link".
///
/// Every figure is the server's. The amount is the order's outstanding
/// balance as the server last stated it; the page never subtracts anything.
///
/// ## No email here
///
/// Wassla does not email payment links, and the Sender is not asked for
/// anyone's address. Sharing goes through the phone's own share sheet.
///
/// ## Staying current without polling forever
///
/// A guest paying is a websocket event first: `payment.*` invalidates this
/// order's resource and the page re-reads within a round trip of the webhook.
/// The fallback poll runs only while a link is live and the app is on screen,
/// backs off from 3 s to a 20 s ceiling, and stops after ten minutes.
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:share_plus/share_plus.dart';

import '../../app/app_state.dart';
import '../../core/api/api_exception.dart';
import '../../core/api/error_codes.dart';
import '../../core/format/locale_formats.dart';
import '../../core/live/live_updates.dart';
import '../../core/money/local_prices.dart';
import '../../core/money/money.dart';
import '../../data/repositories.dart';
import '../../design/components/feedback.dart';
import '../../design/components/money.dart';
import '../../design/components/navigation.dart';
import '../../design/components/primitives.dart';
import '../../design/components/sheets.dart';
import '../../design/components/status.dart';
import '../../design/layout/app_scaffold.dart';
import '../../design/tokens.dart';
import '../../domain/payment.dart';
import '../../l10n/app_localizations.dart';
import '../common/payment_result.dart';

class GuestPaymentSheet extends ConsumerStatefulWidget {
  const GuestPaymentSheet({
    required this.order,
    this.onSettled,
    this.allowSharing = true,
    super.key,
  });

  final PaymentOrder order;

  /// Called once, when the server reports the obligation paid.
  final VoidCallback? onSettled;
  final bool allowSharing;

  static Future<void> show(
    BuildContext context, {
    required PaymentOrder order,
    VoidCallback? onSettled,
    bool allowSharing = true,
  }) {
    return Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (_) => GuestPaymentSheet(
          order: order,
          onSettled: onSettled,
          allowSharing: allowSharing,
        ),
      ),
    );
  }

  @override
  ConsumerState<GuestPaymentSheet> createState() => _GuestPaymentSheetState();
}

enum _Load { loading, ready, failed }

class _GuestPaymentSheetState extends ConsumerState<GuestPaymentSheet>
    with WidgetsBindingObserver {
  static const _pollSteps = <Duration>[
    Duration(seconds: 3),
    Duration(seconds: 3),
    Duration(seconds: 5),
    Duration(seconds: 5),
    Duration(seconds: 10),
  ];
  static const _pollCeiling = Duration(seconds: 20);

  /// The fallback gives up after this. The live event and a return to the app
  /// both still refresh the page; only the timer stops.
  static const _pollBudget = Duration(minutes: 10);

  GuestPaymentLink? _link;
  _Load _load = _Load.loading;

  bool _creating = false;
  bool _revoking = false;
  bool _copied = false;

  /// A failed action, in words, kept on the page until the next action.
  String? _notice;
  StatusTone _noticeTone = StatusTone.bad;

  Timer? _pollTimer;
  Timer? _copiedTimer;
  Duration _pollElapsed = Duration.zero;
  int _pollTick = 0;

  /// Bumped whenever the fallback is cancelled or restarted, so a tick whose
  /// read was in flight at that moment cannot schedule a second loop beside
  /// the new one.
  int _pollGeneration = 0;

  bool _away = false;
  bool _settled = false;
  bool _readingLink = false;
  LiveUnsubscribe? _liveUnsubscribe;

  PaymentRepository get _repo => ref.read(paymentRepositoryProvider);
  String get _reference => widget.order.publicReference;

  bool _canShare(GuestPaymentLink link) =>
      widget.allowSharing && link.canCreate;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _liveUnsubscribe = ref
        .read(liveUpdatesProvider)
        .register(_liveResource(), _onLiveEvent);
    unawaited(_open());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _cancelPoll();
    _copiedTimer?.cancel();
    _liveUnsubscribe?.call();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    switch (state) {
      case AppLifecycleState.hidden:
      case AppLifecycleState.paused:
        _away = true;
        _cancelPoll();
        return;
      case AppLifecycleState.resumed:
        _away = false;
      case AppLifecycleState.inactive:
      case AppLifecycleState.detached:
        return;
    }
    if (_settled) return;
    unawaited(_refreshOrder());
    unawaited(_readLink());
    _restartPolling();
  }

  LiveResource _liveResource() {
    final dealId = widget.order.dealId;
    if (dealId != null) return LiveResource.payment(dealId);
    final requestId = widget.order.deliveryRequestId;
    if (requestId != null) return LiveResource.deposit(requestId);
    return const LiveResource.deals();
  }

  void _onLiveEvent() {
    unawaited(_readLink());
  }

  // -------------------------------------------------------------------------
  // Reading and writing the link
  // -------------------------------------------------------------------------

  Future<void> _open() async {
    setState(() {
      _load = _Load.loading;
      _notice = null;
    });
    try {
      final link = await _repo.guestLink(_reference);
      if (!mounted) return;
      if (link.state == GuestLinkState.none && _canShare(link)) {
        // Never shared before: tapping "Someone else pays" was the request.
        await _create();
        return;
      }
      _adopt(link);
    } on ApiException catch (error) {
      if (!mounted) return;
      if (_isClosedError(error)) {
        await _refreshOrder();
        if (!mounted) return;
      }
      setState(() => _load = _settled ? _Load.ready : _Load.failed);
    }
  }

  Future<void> _readLink() async {
    if (_readingLink || _creating || _revoking || _settled || !mounted) return;
    if (_load == _Load.loading) return;
    _readingLink = true;
    try {
      final link = await _repo.guestLink(_reference);
      if (mounted) _adopt(link);
    } on ApiException {
      // A failed refresh is not news: the last known state still stands.
    } finally {
      _readingLink = false;
    }
  }

  Future<void> _confirmReplace() async {
    final l = L.of(context);
    final confirmed = await confirmAction(
      context,
      title: l.guestNewLinkConfirmTitle,
      body: l.guestNewLinkConfirmBody,
      confirmLabel: l.guestNewLinkRow,
      cancelLabel: l.guestRevokeKeep,
    );
    if (!confirmed || !mounted) return;
    await _create();
  }

  Future<void> _create() async {
    setState(() {
      _creating = true;
      _notice = null;
    });
    try {
      final link = await _repo.createGuestLink(reference: _reference);
      if (!mounted) return;
      _adopt(link);
      _restartPolling();
    } on ApiException catch (error) {
      if (!mounted) return;
      final l = L.of(context);
      if (error.code == ApiErrorCode.guestCheckoutInProgress) {
        _showNotice(l.guestErrorBusy, StatusTone.waiting);
      } else if (!_isClosedError(error)) {
        _showNotice(
          error.isRetryable ? l.guestErrorLoad : l.guestPaymentLinkFailed,
          StatusTone.bad,
        );
      }
      if (!mounted) return;
      setState(() => _load = _Load.ready);
      _creating = false;
      await _readLink();
    } finally {
      if (mounted) {
        ref.invalidate(paymentOrderProvider(_reference));
        setState(() => _creating = false);
      }
    }
  }

  Future<void> _revoke() async {
    final l = L.of(context);
    final confirmed = await confirmAction(
      context,
      title: l.guestRevokeConfirmTitle,
      body: l.guestRevokeConfirmBody,
      confirmLabel: l.guestRevokeAction,
      cancelLabel: l.guestRevokeKeep,
      isDestructive: true,
    );
    if (!confirmed || !mounted) return;

    setState(() {
      _revoking = true;
      _notice = null;
    });
    try {
      final link = await _repo.revokeGuestLink(_reference);
      if (!mounted) return;
      _adopt(link);
      _announce(l.guestRevokedDone);
    } on ApiException catch (error) {
      if (!mounted) return;
      _showNotice(
        error.code == ApiErrorCode.guestCheckoutInProgress
            ? l.guestErrorRevokeBusy
            : l.guestErrorRevoke,
        error.code == ApiErrorCode.guestCheckoutInProgress
            ? StatusTone.waiting
            : StatusTone.bad,
      );
      _revoking = false;
      await _readLink();
    } finally {
      if (mounted) {
        ref.invalidate(paymentOrderProvider(_reference));
        setState(() => _revoking = false);
      }
    }
  }

  void _adopt(GuestPaymentLink link) {
    setState(() {
      _link = link;
      _load = _Load.ready;
    });
    if (link.state == GuestLinkState.paid) {
      final order = ref.read(paymentOrderProvider(_reference));
      if (!order.isLoading && !(order.value?.status.isSettled ?? false)) {
        unawaited(_refreshOrder());
      }
    }
    _syncPolling();
  }

  bool _isClosedError(ApiException error) =>
      error.code == ApiErrorCode.nothingOutstanding ||
      error.code == ApiErrorCode.orderNotCollectable;

  // -------------------------------------------------------------------------
  // Settlement
  // -------------------------------------------------------------------------

  Future<void> _refreshOrder() async {
    if (!mounted) return;
    try {
      final provider = paymentOrderProvider(_reference);
      ref.invalidate(provider);
      await ref.read(provider.future);
    } on Object {
      // The provider keeps the last confirmed order and exposes the error.
    }
  }

  void _markSettled() {
    if (_settled) return;
    _settled = true;
    _cancelPoll();
    _liveUnsubscribe?.call();
    _liveUnsubscribe = null;
    if (mounted) setState(() {});
    widget.onSettled?.call();
  }

  // -------------------------------------------------------------------------
  // Fallback polling
  // -------------------------------------------------------------------------

  bool get _pollingApplies =>
      !_settled && !_away && _link?.state == GuestLinkState.active;

  void _cancelPoll() {
    _pollGeneration++;
    _pollTimer?.cancel();
    _pollTimer = null;
  }

  void _syncPolling() {
    if (!_pollingApplies) {
      _cancelPoll();
      return;
    }
    if (_pollTimer == null) _schedulePoll();
  }

  void _restartPolling() {
    _cancelPoll();
    _pollTick = 0;
    _pollElapsed = Duration.zero;
    _syncPolling();
  }

  void _schedulePoll() {
    if (!mounted || !_pollingApplies) return;
    if (_pollElapsed >= _pollBudget) {
      _pollTimer = null;
      return;
    }
    final delay = _pollTick < _pollSteps.length
        ? _pollSteps[_pollTick]
        : _pollCeiling;
    _pollTick++;
    _pollElapsed += delay;
    final generation = _pollGeneration;
    _pollTimer = Timer(delay, () async {
      await _refreshOrder();
      if (generation == _pollGeneration) _schedulePoll();
    });
  }

  // -------------------------------------------------------------------------
  // Actions
  // -------------------------------------------------------------------------

  Future<void> _share(String url, String amount) async {
    final l = L.of(context);
    setState(() => _notice = null);
    try {
      await SharePlus.instance.share(
        ShareParams(
          text: l.guestShareMessage(amount, url),
          subject: l.guestShareSubject,
        ),
      );
    } catch (_) {
      if (mounted) _showNotice(l.guestErrorShare, StatusTone.neutral);
    }
  }

  Future<void> _copy(String url) async {
    final l = L.of(context);
    await Clipboard.setData(ClipboardData(text: url));
    if (!mounted) return;
    HapticFeedback.selectionClick();
    _copiedTimer?.cancel();
    setState(() {
      _copied = true;
      _notice = null;
    });
    _announce(l.guestLinkCopied);
    _copiedTimer = Timer(const Duration(seconds: 2), () {
      if (mounted) setState(() => _copied = false);
    });
  }

  void _showNotice(String message, StatusTone tone) {
    setState(() {
      _notice = message;
      _noticeTone = tone;
    });
  }

  void _announce(String message) {
    final view = View.maybeOf(context);
    if (view == null) return;
    unawaited(
      SemanticsService.sendAnnouncement(
        view,
        message,
        Directionality.of(context),
      ),
    );
  }

  // -------------------------------------------------------------------------
  // Build
  // -------------------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    final l = L.of(context);
    final locale = Localizations.localeOf(context);
    final provider = paymentOrderProvider(_reference);
    final current = ref.watch(provider);
    ref.listen(provider, (previous, next) {
      if (next case AsyncData(:final value) when !next.isLoading) {
        if (value.status.isSettled) {
          _markSettled();
          return;
        }
        final previousOrder = previous?.value;
        if (previousOrder == null) return;
        final before = previousOrder.latestAttempt;
        final after = value.latestAttempt;
        if (after?.id != before?.id || after?.status != before?.status) {
          unawaited(_readLink());
        }
      }
    });
    final order = current.value;

    if (order != null && order.status.isSettled) {
      return AppScaffold(
        topBar: AppTopBar(title: l.guestPaymentTitle, showBack: true),
        body: Center(
          child: SingleChildScrollView(
            padding: AppScrollPadding.pageWithFooter(context),
            // The one payment that settled it, not the running total (J7D).
            child: _PaidView(
              amount: lastPaymentOf(order),
              charged: chargedPaymentOf(order),
            ),
          ),
        ),
        footer: AppButton(
          label: l.actionContinue,
          icon: Icons.arrow_forward_rounded,
          onPressed: () => Navigator.of(context).maybePop(),
        ),
      );
    }

    // The server's outstanding balance: from the link read when there is one,
    // from the order the page was opened on until then.
    final amount = _link?.amount ?? order?.outstanding ?? order?.amount;
    final amountText = amount?.format(locale) ?? '';
    final link = _link;
    final title = !widget.allowSharing || (link != null && !_canShare(link))
        ? l.guestManagePaymentLink
        : l.guestPaymentTitle;
    final caption =
        link != null &&
            link.state == GuestLinkState.active &&
            link.expiresAt != null
        ? l.guestWorksUntil(LocaleFormats.dayMonth(locale, link.expiresAt!))
        : null;
    final footer = _footer(l, link, amountText);

    return AppScaffold(
      topBar: AppTopBar(
        title: title,
        subtitle: l.guestPaymentSubtitle,
        showBack: true,
      ),
      body: ListView(
        padding: footer == null
            ? AppScrollPadding.page(context, top: AppSpace.sm)
            : AppScrollPadding.pageWithFooter(context, top: AppSpace.sm),
        children: [
          if (amount != null)
            MoneyHero(
              label: _heroLabel(l, order ?? widget.order),
              amount: amount,
              side: MoneySide.pays,
              caption: caption,
            ),
          if (current.hasError) ...[
            const SizedBox(height: AppSpace.lg),
            InfoNotice(
              message: l.paymentStatusRefreshFailed,
              actionLabel: l.actionRefresh,
              onAction: _refreshOrder,
            ),
          ],
          if (_notice != null) ...[
            const SizedBox(height: AppSpace.lg),
            InfoNotice(
              message: _notice!,
              tone: _noticeTone,
              icon: _noticeTone == StatusTone.waiting
                  ? Icons.hourglass_top_rounded
                  : Icons.error_outline_rounded,
            ),
          ],
          const SizedBox(height: AppSpace.lg),
          ..._body(context, l, link),
        ],
      ),
      footer: footer,
    );
  }

  Widget? _footer(L l, GuestPaymentLink? link, String amountText) {
    if (_load != _Load.ready || link == null) return null;
    if (link.state == GuestLinkState.active &&
        !link.checkoutInProgress &&
        link.isShareable &&
        _canShare(link)) {
      return AppButton(
        label: l.guestShareAction,
        icon: Icons.share_rounded,
        onPressed: () => _share(link.paymentLink!, amountText),
      );
    }
    final offerCreate =
        _canShare(link) &&
        switch (link.state) {
          GuestLinkState.active =>
            !link.isShareable && !link.checkoutInProgress,
          GuestLinkState.expired ||
          GuestLinkState.revoked ||
          GuestLinkState.none => true,
          _ => false,
        };
    if (!offerCreate) return null;
    return AppButton(
      label: link.state == GuestLinkState.none
          ? l.guestCreateAction
          : l.guestCreateNewAction,
      icon: Icons.add_link_rounded,
      isLoading: _creating,
      onPressed: _creating ? null : _create,
    );
  }

  List<Widget> _body(BuildContext context, L l, GuestPaymentLink? link) {
    if (_load == _Load.loading || (_creating && link == null)) {
      return const [_LoadingBlock()];
    }
    if (_load == _Load.failed || link == null) {
      return [
        InfoNotice(
          message: l.guestErrorLoad,
          tone: StatusTone.bad,
          icon: Icons.wifi_off_rounded,
          actionLabel: l.actionRetry,
          onAction: _open,
        ),
      ];
    }

    return switch (link.state) {
      GuestLinkState.active when link.checkoutInProgress => [
        InfoNotice(
          title: l.guestStatusPaying,
          message: l.guestStatusPayingBody,
          tone: StatusTone.waiting,
          icon: Icons.hourglass_top_rounded,
        ),
      ],
      GuestLinkState.active when link.isShareable && _canShare(link) => [
        AppRowCard(
          children: [
            _LinkRow(
              url: link.paymentLink!,
              copied: _copied,
              onCopy: () => _copy(link.paymentLink!),
            ),
            AppRow(
              icon: Icons.refresh_rounded,
              title: l.guestNewLinkRow,
              subtitle: l.guestNewLinkRowHint,
              trailing: _creating
                  ? const SizedBox.square(
                      dimension: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : null,
              onTap: _creating || _revoking ? null : _confirmReplace,
            ),
            if (link.canRevoke)
              _DangerRow(
                icon: Icons.link_off_rounded,
                title: l.guestRevokeAction,
                busy: _revoking,
                onTap: _creating || _revoking ? null : _revoke,
              ),
          ],
        ),
      ],
      GuestLinkState.active when !_canShare(link) => [
        InfoNotice(
          title: l.guestShareUnavailable,
          tone: StatusTone.neutral,
          icon: Icons.link_rounded,
        ),
        if (link.canRevoke) ...[
          const SizedBox(height: AppSpace.lg),
          AppRowCard(
            children: [
              _DangerRow(
                icon: Icons.link_off_rounded,
                title: l.guestRevokeAction,
                busy: _revoking,
                onTap: _revoking ? null : _revoke,
              ),
            ],
          ),
        ],
      ],
      // Live, but issued before links could be shown again: say so, and let
      // the Sender replace it deliberately rather than doing it for them.
      GuestLinkState.active => [
        InfoNotice(
          title: l.guestStatusHidden,
          message: l.guestStatusHiddenBody,
          tone: StatusTone.neutral,
          icon: Icons.info_outline_rounded,
        ),
      ],
      GuestLinkState.expired => [
        InfoNotice(
          title: l.guestStatusExpired,
          message: _canShare(link) ? l.guestStatusNewLinkBody : '',
          tone: StatusTone.neutral,
          icon: Icons.timer_off_outlined,
        ),
      ],
      GuestLinkState.revoked => [
        InfoNotice(
          title: l.guestStatusRevoked,
          message: _canShare(link) ? l.guestStatusNewLinkBody : '',
          tone: StatusTone.neutral,
          icon: Icons.link_off_rounded,
        ),
      ],
      GuestLinkState.closed => [
        InfoNotice(
          title: l.guestStatusClosed,
          tone: StatusTone.neutral,
          icon: Icons.block_rounded,
        ),
      ],
      // Never shared and the automatic first issue did not go through; the
      // notice above says why.
      GuestLinkState.none => [
        if (!_canShare(link)) InfoNotice(message: l.guestShareUnavailable),
      ],
      GuestLinkState.paid || GuestLinkState.unknown => [
        InfoNotice(
          message: l.guestErrorLoad,
          tone: StatusTone.bad,
          icon: Icons.error_outline_rounded,
          actionLabel: l.actionRetry,
          onAction: _open,
        ),
      ],
    };
  }
}

/// "They pay" for a plain delivery balance; names deposit, remaining balance,
/// or boost explicitly when it is one of those.
String _heroLabel(L l, PaymentOrder order) => switch (order.purpose) {
  PaymentPurpose.postingDeposit => l.guestPurposeDeposit,
  PaymentPurpose.dealBalance =>
    order.hasCredit || (order.paid?.isPositive ?? false)
        ? l.guestPurposeRemaining
        : l.guestHeroLabel,
  PaymentPurpose.boost => l.guestPurposeBoost,
  PaymentPurpose.unknown => l.guestPurposeOther,
};

// ---------------------------------------------------------------------------
// Pieces
// ---------------------------------------------------------------------------

class _LinkRow extends StatelessWidget {
  const _LinkRow({
    required this.url,
    required this.copied,
    required this.onCopy,
  });

  final String url;
  final bool copied;
  final VoidCallback onCopy;

  @override
  Widget build(BuildContext context) {
    final l = L.of(context);
    final c = context.colors;
    final text = Theme.of(context).textTheme;
    final shown = url.replaceFirst(RegExp(r'^https?://'), '');

    return Semantics(
      button: true,
      label:
          '${l.guestLinkLabel}, ${copied ? l.guestLinkCopied : l.guestTrustHint}',
      onTap: onCopy,
      child: InkWell(
        onTap: onCopy,
        borderRadius: AppRadius.rSm,
        child: ConstrainedBox(
          constraints: const BoxConstraints(
            minHeight: AppSpace.minTapTarget + AppSpace.sm,
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: AppSpace.sm),
            child: Row(
              children: [
                ConstrainedBox(
                  constraints: const BoxConstraints(minWidth: 40),
                  child: Center(
                    widthFactor: 1,
                    child: Icon(
                      Icons.link_rounded,
                      size: AppIconSize.large,
                      color: c.textPrimary,
                    ),
                  ),
                ),
                const SizedBox(width: AppSpace.md),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      // A URL is a machine token: always LTR, even in Arabic.
                      Align(
                        alignment: AlignmentDirectional.centerStart,
                        child: Directionality(
                          textDirection: TextDirection.ltr,
                          child: Text(
                            shown,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            textAlign: TextAlign.left,
                            style: text.titleSmall,
                          ),
                        ),
                      ),
                      Text(
                        copied ? l.guestLinkCopied : l.guestTrustHint,
                        style: text.bodyMedium?.copyWith(
                          color: copied ? c.success : c.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: AppSpace.sm),
                AppIconButton(
                  icon: copied ? Icons.check_rounded : Icons.copy_rounded,
                  label: copied ? l.guestCopiedAction : l.guestCopyAction,
                  tone: copied ? c.success : c.info,
                  onPressed: onCopy,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _DangerRow extends StatelessWidget {
  const _DangerRow({
    required this.icon,
    required this.title,
    required this.busy,
    required this.onTap,
  });

  final IconData icon;
  final String title;
  final bool busy;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final text = Theme.of(context).textTheme;
    return MergeSemantics(
      child: Semantics(
        button: true,
        enabled: onTap != null,
        child: InkWell(
          onTap: onTap,
          borderRadius: AppRadius.rSm,
          child: ConstrainedBox(
            constraints: const BoxConstraints(
              minHeight: AppSpace.minTapTarget + AppSpace.sm,
            ),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: AppSpace.sm),
              child: Row(
                children: [
                  ConstrainedBox(
                    constraints: const BoxConstraints(minWidth: 40),
                    child: Center(
                      widthFactor: 1,
                      child: Icon(
                        icon,
                        size: AppIconSize.large,
                        color: c.danger,
                      ),
                    ),
                  ),
                  const SizedBox(width: AppSpace.md),
                  Expanded(
                    child: Text(
                      title,
                      style: text.titleSmall?.copyWith(color: c.danger),
                    ),
                  ),
                  const SizedBox(width: AppSpace.sm),
                  if (busy)
                    const SizedBox.square(
                      dimension: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  else
                    Icon(
                      Icons.chevron_right_rounded,
                      size: AppIconSize.large,
                      color: c.textTertiary,
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _LoadingBlock extends StatelessWidget {
  const _LoadingBlock();

  @override
  Widget build(BuildContext context) => const Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      SkeletonLines(count: 2),
      SizedBox(height: AppSpace.lg),
      SkeletonBox(width: double.infinity, height: AppSpace.minTapTarget + 6),
      SizedBox(height: AppSpace.sm),
      SkeletonBox(width: double.infinity, height: AppSpace.minTapTarget + 6),
    ],
  );
}

/// The whole page once the obligation is paid: nothing left to share, copy
/// or turn off — a result, and the way on.
class _PaidView extends StatelessWidget {
  const _PaidView({required this.amount, this.charged});

  final Money? amount;

  /// What the owner's card was charged when that was not euros. Always null for
  /// a guest payment.
  final Money? charged;

  @override
  Widget build(BuildContext context) {
    final l = L.of(context);
    final c = context.colors;
    final text = Theme.of(context).textTheme;
    final locale = Localizations.localeOf(context);
    final shown = charged ?? amount;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Center(
          child: PaymentResultMark(kind: PaymentResultKind.received, size: 56),
        ),
        const SizedBox(height: AppSpace.lg),
        Semantics(
          liveRegion: true,
          header: true,
          child: Text(
            l.guestPaidTitle,
            textAlign: TextAlign.center,
            style: text.headlineSmall,
          ),
        ),
        const SizedBox(height: AppSpace.sm),
        Text(
          shown != null && shown.isPositive
              ? l.guestPaidBody(shown.format(locale))
              : l.guestPaidBodyPlain,
          textAlign: TextAlign.center,
          style: text.bodyMedium?.copyWith(color: c.textSecondary),
        ),
      ],
    );
  }
}
