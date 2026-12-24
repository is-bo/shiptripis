/// Post-refusal outcome screens: "You refused the parcel" (traveler) and
/// "{name} refused the parcel" (sender).
///
/// Every amount shown here comes directly from the server:
/// `refusal_settlement` (from `/problems`) and `CancellationQuote`
/// (from `/cancellation`).
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart' show CameraDevice, ImageSource;

import '../../app/app_state.dart';
import '../../app/router.dart';
import '../../core/api/api_exception.dart';
import '../../core/format/sentences.dart';
import '../../core/media/photo_prepare.dart' show readHead, sniffImageType;
import '../../core/media/pick_blocked_message.dart';
import '../../core/media/pick_guard.dart';
import '../../core/session/session.dart';
import '../../data/repositories.dart';
import '../../design/components/feedback.dart';
import '../../design/components/money.dart';
import '../../design/components/navigation.dart';
import '../../design/components/primitives.dart';
import '../../design/layout/app_scaffold.dart';
import '../../design/tokens.dart';
import '../../domain/cancellation.dart';
import '../../domain/problems.dart';
import '../../l10n/app_localizations.dart';
import '../problems/problem_widgets.dart';
import 'deal_parts.dart';
import 'parcel_refusal.dart' show refusalReasonLabel;

const _maxPhotoBytes = 10 * 1024 * 1024;
const _cameraMaxDimension = 1600.0;
const _cameraQuality = 85;

class ParcelRefusedScreen extends ConsumerStatefulWidget {
  const ParcelRefusedScreen({required this.dealId, super.key});

  final int dealId;

  @override
  ConsumerState<ParcelRefusedScreen> createState() =>
      _ParcelRefusedScreenState();
}

class _ParcelRefusedScreenState extends ConsumerState<ParcelRefusedScreen> {
  bool _uploadingPhoto = false;
  late final AccountSession? _session;

  bool get _sameSession =>
      _session != null && ref.read(accountSessionProvider) == _session;

  @override
  void initState() {
    super.initState();
    _session = ref.read(accountSessionProvider);
  }

  Future<void> _addPhotoToRefusal(ShipmentProblem refusal) async {
    if (_uploadingPhoto || !mounted || !_sameSession) return;
    final l = L.of(context);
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
        if (mounted) AppSnack.info(context, l.takeDifferentErrorPhotoTooLarge);
        return;
      }
      final type = sniffImageType(await readHead(picked.path));
      if (type != 'image/jpeg' && type != 'image/png') {
        if (mounted) AppSnack.info(context, l.problemPhotoInvalid);
        return;
      }
      if (!mounted || !_sameSession) return;
      setState(() => _uploadingPhoto = true);
      await ref
          .read(problemRepositoryProvider)
          .addPhotoFile(
            dealId: widget.dealId,
            problemId: refusal.id,
            filePath: picked.path,
            fileName: picked.name,
          );
      if (!mounted || !_sameSession) return;
      ref.invalidate(dealProblemsProvider(widget.dealId));
      AppSnack.success(context, l.problemPhotoAttached);
    } on PickBlockedException catch (error) {
      if (mounted) AppSnack.info(context, l.pickBlocked(error));
    } on ApiException catch (error) {
      if (mounted) AppSnack.failure(context, error);
    } on Exception {
      if (mounted) AppSnack.info(context, l.profilePhotoPickFailed);
    } finally {
      if (mounted) setState(() => _uploadingPhoto = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = L.of(context);
    final deal = ref.watch(dealDetailProvider(widget.dealId)).value;
    final accountId = ref.watch(accountProvider.select((a) => a?.id));
    if (!DealGate.canOpen(ref, deal) || accountId == null) {
      return AppScaffold(
        topBar: AppTopBar(title: l.refuseParcelTitle, showBack: true),
        body: DealGate(
          dealId: widget.dealId,
          builder: (_, _, _) => const SkeletonDetail(),
        ),
      );
    }

    final currentDeal = deal!;
    final isSender = currentDeal.isSender(accountId);
    final name = otherPerson(l, currentDeal, isSender: isSender);
    final problems = ref.watch(dealProblemsProvider(widget.dealId)).value;
    final refusal = problems?.liveRefusal;
    final quoteAsync = ref.watch(dealCancellationQuoteProvider(widget.dealId));
    final canCancel = quoteAsync.value?.allowed ?? false;
    final matchId = currentDeal.matchId;

    final title = isSender
        ? personSentence(l.refusedSenderTitle(name))
        : l.refusedTravelerTitle;
    final reason = refusal?.refusalReason;
    final subtitle = isSender
        ? (reason == null
              ? l.refusedSenderSubtitle
              : l.refusedSenderSubtitleWithReason(
                  refusalReasonLabel(l, reason).toLowerCase(),
                ))
        : l.refusedTravelerSubtitle(name);

    final footerButtons = <Widget>[
      if (matchId != null)
        AppButton(
          label: l.refusedMessagePerson(name),
          onPressed: () =>
              context.openChatThread(matchId, dealId: currentDeal.id),
        ),
      if (canCancel)
        AppButton(
          label: l.refusedCancelDelivery,
          variant: AppButtonVariant.destructive,
          onPressed: () => context.openCancel(currentDeal.id),
        ),
    ];

    return AppScaffold(
      topBar: AppTopBar(
        title: title,
        subtitle: subtitle,
        showBack: true,
        leading: isSender
            ? null
            : AppIconButton(
                icon: Icons.close_rounded,
                label: MaterialLocalizations.of(context).closeButtonTooltip,
                onPressed: () => Navigator.of(context).maybePop(),
              ),
        actions: [DeliveryHelpLink(deal: currentDeal)],
      ),
      footer: footerButtons.isEmpty
          ? null
          : Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final (i, btn) in footerButtons.indexed) ...[
                  if (i > 0) const SizedBox(height: AppSpace.sm),
                  btn,
                ],
              ],
            ),
      body: ListView(
        padding: footerButtons.isEmpty
            ? AppScrollPadding.page(context, top: AppSpace.xs)
            : AppScrollPadding.pageWithFooter(context, top: AppSpace.xs),
        children: isSender
            ? _senderCards(context, name, quoteAsync)
            : _travelerCards(context, name, problems, refusal, quoteAsync),
      ),
    );
  }

  List<Widget> _travelerCards(
    BuildContext context,
    String name,
    DealProblems? problems,
    ShipmentProblem? refusal,
    AsyncValue<CancellationQuote> quoteAsync,
  ) {
    final l = L.of(context);
    final c = context.colors;
    final locale = Localizations.localeOf(context);
    final comp = problems?.refusalSettlement?.travelerCompensation;
    final showWasslaCard =
        refusal != null &&
        ((!refusal.hasPhoto && refusal.reportedByMe) ||
            (refusal.hasPhoto && comp != null && comp.isPositive));

    return [
      _OutcomeCard(
        icon: Icons.inventory_2_outlined,
        iconColor: c.success,
        title: personSentence(l.refusedTravelerBringsTitle(name)),
        body: l.refusedTravelerBringsBody,
      ),
      if (showWasslaCard) ...[
        const SizedBox(height: AppSpace.md),
        if (refusal.hasPhoto)
          _OutcomeCard(
            icon: Icons.verified_user_outlined,
            iconColor: c.info,
            title: l.refusedTravelerWasslaTitle,
            body: l.refusedTravelerWasslaBody(comp!.format(locale)),
          )
        else
          _OutcomeCard(
            icon: Icons.add_a_photo_outlined,
            iconColor: c.attention,
            title: l.refusedTravelerNoPhotoTitle,
            body: l.refusedTravelerNoPhotoBody,
            extra: Padding(
              padding: const EdgeInsets.only(top: AppSpace.md),
              child: AppButton(
                label: l.refusedAddPhotoAction,
                icon: Icons.photo_camera_outlined,
                variant: AppButtonVariant.secondary,
                isLoading: _uploadingPhoto,
                onPressed: () => _addPhotoToRefusal(refusal),
              ),
            ),
          ),
      ],
      const SizedBox(height: AppSpace.md),
      _TravelerCancelCard(
        name: name,
        quoteAsync: quoteAsync,
        onRetry: () =>
            ref.invalidate(dealCancellationQuoteProvider(widget.dealId)),
      ),
    ];
  }

  List<Widget> _senderCards(
    BuildContext context,
    String name,
    AsyncValue<CancellationQuote> quoteAsync,
  ) {
    final l = L.of(context);
    final c = context.colors;
    return [
      _OutcomeCard(
        icon: Icons.inventory_2_outlined,
        iconColor: c.success,
        title: l.refusedSenderBringTitle,
        body: l.refusedSenderBringBody(name),
      ),
      const SizedBox(height: AppSpace.md),
      _SenderCancelCard(
        name: name,
        quoteAsync: quoteAsync,
        onRetry: () =>
            ref.invalidate(dealCancellationQuoteProvider(widget.dealId)),
      ),
    ];
  }
}

class _OutcomeCard extends StatelessWidget {
  const _OutcomeCard({
    required this.icon,
    required this.iconColor,
    required this.title,
    this.body,
    this.extra,
  });

  final IconData icon;
  final Color iconColor;
  final String title;
  final String? body;
  final Widget? extra;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final text = Theme.of(context).textTheme;
    return AppCard(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: AppIconSize.large, color: iconColor),
          const SizedBox(width: AppSpace.md),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: text.titleSmall),
                if (body != null) ...[
                  const SizedBox(height: AppSpace.xs),
                  Text(
                    body!,
                    style: text.bodyMedium?.copyWith(color: c.textSecondary),
                  ),
                ],
                ?extra,
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _TravelerCancelCard extends StatelessWidget {
  const _TravelerCancelCard({
    required this.name,
    required this.quoteAsync,
    required this.onRetry,
  });

  final String name;
  final AsyncValue<CancellationQuote> quoteAsync;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final l = L.of(context);
    final c = context.colors;
    final text = Theme.of(context).textTheme;
    final bodyStyle = text.bodyMedium?.copyWith(color: c.textSecondary);

    final content = quoteAsync.when(
      loading: () => const Padding(
        padding: EdgeInsets.only(top: AppSpace.sm),
        child: SizedBox(
          width: 20,
          height: 20,
          child: CircularProgressIndicator.adaptive(strokeWidth: 2),
        ),
      ),
      error: (error, _) => Padding(
        padding: const EdgeInsets.only(top: AppSpace.xs),
        child: InlineFailure(error: error, onRetry: onRetry),
      ),
      data: (quote) {
        if (!quote.allowed) {
          return Padding(
            padding: const EdgeInsets.only(top: AppSpace.xs),
            child: Text(l.cancelNotAllowedTitle, style: bodyStyle),
          );
        }
        // Only state a full refund + no pay when the server's quote actually says so.
        final isFullRefundNoPay =
            !quote.isMoneyless &&
            !quote.compensatesTraveler &&
            quote.collected != null &&
            quote.senderRefund != null &&
            quote.senderRefund!.minorUnits == quote.collected!.minorUnits;
        final textBody = quote.isMoneyless
            ? l.depositRefundNote
            : isFullRefundNoPay
            ? l.refusedTravelerCancelFullRefund(name)
            : l.refusedTravelerCancelGeneric;
        return Padding(
          padding: const EdgeInsets.only(top: AppSpace.xs),
          child: Text(textBody, style: bodyStyle),
        );
      },
    );

    return _OutcomeCard(
      icon: Icons.event_busy_outlined,
      iconColor: c.attention,
      title: l.refusedTravelerCancelTitle,
      extra: content,
    );
  }
}

class _SenderCancelCard extends StatelessWidget {
  const _SenderCancelCard({
    required this.name,
    required this.quoteAsync,
    required this.onRetry,
  });

  final String name;
  final AsyncValue<CancellationQuote> quoteAsync;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final l = L.of(context);
    final c = context.colors;
    final text = Theme.of(context).textTheme;
    final bodyStyle = text.bodyMedium?.copyWith(color: c.textSecondary);

    final content = quoteAsync.when(
      loading: () => const Padding(
        padding: EdgeInsets.only(top: AppSpace.sm),
        child: SizedBox(
          width: 20,
          height: 20,
          child: CircularProgressIndicator.adaptive(strokeWidth: 2),
        ),
      ),
      error: (error, _) => Padding(
        padding: const EdgeInsets.only(top: AppSpace.xs),
        child: InlineFailure(error: error, onRetry: onRetry),
      ),
      data: (quote) {
        if (!quote.allowed) {
          return Padding(
            padding: const EdgeInsets.only(top: AppSpace.xs),
            child: Text(l.cancelNotAllowedTitle, style: bodyStyle),
          );
        }
        if (quote.isMoneyless) {
          return Padding(
            padding: const EdgeInsets.only(top: AppSpace.xs),
            child: Text(l.depositRefundNote, style: bodyStyle),
          );
        }
        return Padding(
          padding: const EdgeInsets.only(top: AppSpace.sm),
          child: MoneyBreakdown(
            lines: [
              if (quote.collected != null)
                MoneyLine(
                  label: l.refusedMoneyYouPaid,
                  amount: quote.collected!,
                ),
              if (quote.travelerCompensation != null &&
                  quote.travelerCompensation!.isPositive)
                MoneyLine(
                  label: l.refusedMoneyToTraveler(name),
                  amount: quote.travelerCompensation!,
                ),
              if (quote.platformFee != null && quote.platformFee!.isPositive)
                MoneyLine(
                  label: l.refusedMoneyWasslaFee,
                  amount: quote.platformFee!,
                ),
              if (quote.senderRefund != null)
                MoneyLine.total(
                  label: l.refusedMoneyBackToYou,
                  amount: quote.senderRefund!,
                ),
            ],
          ),
        );
      },
    );

    return _OutcomeCard(
      icon: Icons.event_busy_outlined,
      iconColor: c.attention,
      title: l.refusedSenderCancelTitle,
      extra: content,
    );
  }
}
