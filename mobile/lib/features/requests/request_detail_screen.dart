/// One delivery request, as its sender sees it.
///
/// The screen answers two questions in order: *is this actually live?* and
/// *what do I do next?* A request sitting at `awaiting_deposit` looks posted
/// but is invisible to every traveller, and that gap is the single most
/// expensive misunderstanding this surface can create — so the status leads,
/// the explanation is stated rather than implied, and the primary action is
/// whatever unblocks it.
///
/// The proposed reward is shown as an *intent*, never as a price. There is no
/// agreed number until an offer is accepted, and labelling it as one here
/// would make every later negotiation feel like a downgrade.
///
/// Actions are driven by [RequestStatus] alone. Cancellation in particular is
/// only offered where the parcel endpoint can serve it; once a Deal exists the
/// server answers `deal_cancellation_not_available`, and this screen explains
/// that rather than repeating the attempt.
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/app_state.dart';
import '../../app/router.dart';
import '../../core/api/api_exception.dart';
import '../../core/api/error_codes.dart';
import '../../core/format/locale_formats.dart';
import '../../core/session/session.dart';
import '../../core/time/place_clock.dart';
import '../../data/repositories.dart';
import '../../design/components/feedback.dart';
import '../../design/components/images.dart';
import '../../design/components/money.dart';
import '../../design/components/navigation.dart';
import '../../design/components/place.dart';
import '../../design/components/primitives.dart';
import '../../design/components/route.dart';
import '../../design/components/sheets.dart';
import '../../design/components/status.dart';
import '../../design/components/tracking.dart';
import '../../design/layout/app_scaffold.dart';
import '../../design/tokens.dart';
import '../../domain/delivery_request.dart';
import '../../domain/location.dart';
import '../../domain/offer.dart';
import '../../domain/payment.dart';
import '../../domain/pricing.dart';
import '../../l10n/app_localizations.dart';
import '../common/formatters.dart';
import '../common/status_copy.dart';
import '../offers/offer_deadline.dart';
import 'request_labels.dart';

final _requestPricingProvider = FutureProvider.autoDispose
    .family<RequestPricing, int>((ref, id) async {
      return ref
          .watch(requestRepositoryProvider)
          .requestPricing(id, cancelToken: cancelOnDispose(ref));
    });

class RequestDetailScreen extends ConsumerStatefulWidget {
  const RequestDetailScreen({required this.requestId, super.key});

  final int requestId;

  @override
  ConsumerState<RequestDetailScreen> createState() =>
      _RequestDetailScreenState();
}

class _RequestDetailScreenState extends ConsumerState<RequestDetailScreen> {
  bool _cancelling = false;

  /// A refusal that has to stay on screen. A toast is the wrong shape for
  /// "this cannot be cancelled here, and here is where it can".
  String? _blockedNotice;

  Future<void> _cancel(DeliveryRequest request) async {
    final l = L.of(context);

    final confirmed = await confirmAction(
      context,
      title: l.requestCancelConfirmTitle,
      body: l.requestCancelConfirmBody,
      confirmLabel: l.requestCancelAction,
      cancelLabel: l.actionNotNow,
      isDestructive: true,
    );
    if (!confirmed || !mounted) return;

    setState(() {
      _cancelling = true;
      _blockedNotice = null;
    });

    try {
      await ref.read(requestRepositoryProvider).cancel(request.id);
      if (!mounted) return;
      refreshVolatileState(ref);
      AppSnack.success(context, l.requestCancelled);
      context.pop();
    } on ApiException catch (error) {
      if (!mounted) return;

      // Both of these mean the request moved on while this screen was open.
      // Re-fetch so the buttons stop offering something the server refuses.
      if (error.code.impliesStaleClientState) refreshVolatileState(ref);

      final explanation = switch (error.code) {
        ApiErrorCode.dealCancellationNotAvailable => l.requestCancelViaDealBody,
        ApiErrorCode.parcelNotCancellable => l.requestCancelNotCancellableBody,
        _ => null,
      };

      if (explanation == null) {
        AppSnack.failure(context, error);
      } else {
        setState(() => _blockedNotice = explanation);
      }
    } finally {
      if (mounted) setState(() => _cancelling = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = L.of(context);
    final request = ref.watch(requestDetailProvider(widget.requestId));

    return AppScaffold(
      topBar: AppTopBar(title: l.requestDetailTitle, showBack: true),
      body: RefreshIndicator(
        onRefresh: () async =>
            ref.invalidate(requestDetailProvider(widget.requestId)),
        child: AsyncView<DeliveryRequest>(
          value: request,
          onRetry: () =>
              ref.invalidate(requestDetailProvider(widget.requestId)),
          loading: () => ListView(
            padding: AppScrollPadding.page(context),
            children: const [SkeletonDetail()],
          ),
          data: (data) => _body(context, l, data),
        ),
      ),
      footer: request.value == null
          ? null
          : _footer(context, l, request.value!),
    );
  }

  Widget _body(BuildContext context, L l, DeliveryRequest request) {
    final locale = Localizations.localeOf(context);
    final c = context.colors;
    final text = Theme.of(context).textTheme;
    final status = requestStatusCopy(context, request.status);

    final pickup = request.pickupLocation;
    final delivery = request.deliveryLocation;
    final pickupZone = request.pickupPlace?.timeZone;
    final deliveryZone = request.deliveryPlace?.timeZone;
    final reward = request.senderProposedReward;
    final declared = request.declaredValue;

    return ListView(
      padding: request.status.isFinished
          ? AppScrollPadding.page(context)
          : AppScrollPadding.pageWithFooter(context),
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(child: Text(request.title, style: text.headlineSmall)),
            const SizedBox(width: AppSpace.md),
            StatusPill(
              label: status.label,
              tone: status.tone,
              icon: status.icon,
              semanticPrefix: l.a11yStatusPrefix,
            ),
          ],
        ),
        const SizedBox(height: AppSpace.lg),

        if (request.trackingNumber != null) ...[
          TrackingNumberView(number: request.trackingNumber),
          const SizedBox(height: AppSpace.lg),
        ],

        if (_blockedNotice != null) ...[
          InfoNotice(
            title: l.cancelNotAllowedTitle,
            message: _blockedNotice!,
            tone: StatusTone.waiting,
            icon: Icons.info_outline_rounded,
          ),
          const SizedBox(height: AppSpace.lg),
        ],

        if (request.status == RequestStatus.awaitingDeposit) ...[
          InfoNotice(
            title: l.requestNotPublishedTitle,
            message: l.requestAwaitingDepositNotice,
            tone: StatusTone.action,
            icon: Icons.visibility_off_outlined,
          ),
          const SizedBox(height: AppSpace.lg),
        ],

        if (request.isTargeted) ...[
          InfoNotice(
            message: l.requestTargetedNotice,
            icon: Icons.person_outline_rounded,
          ),
          const SizedBox(height: AppSpace.lg),
        ],

        SectionHeader(title: l.requestRouteSection),
        AppCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // The route is the two canonical places (J7B). It used to be
              // drawn from the optional meeting points, which most requests
              // do not have, so the card rendered empty.
              if (requestHasRoute(request))
                RouteSummary(
                  from: requestPickupLabel(l, request),
                  to: requestDeliveryLabel(l, request),
                  style: text.titleMedium,
                )
              else
                Text(
                  l.requestRouteNotRecorded,
                  style: text.bodyMedium?.copyWith(color: c.textSecondary),
                ),
              // The meeting points, when the sender chose them, are detail
              // inside the route rather than the route itself.
              if (pickup != null || delivery != null)
                const SizedBox(height: AppSpace.md),
              if (pickup != null)
                DetailRow(
                  label: l.requestPickupLocation,
                  value: Text(_placeLabel(pickup), textAlign: TextAlign.end),
                ),
              if (delivery != null)
                DetailRow(
                  label: l.requestDeliveryLocation,
                  value: Text(_placeLabel(delivery), textAlign: TextAlign.end),
                ),
              if (pickup != null && !pickup.isExact) ...[
                const SizedBox(height: AppSpace.sm),
                Text(
                  l.locationHiddenUntilFunded,
                  style: text.bodySmall?.copyWith(color: c.textTertiary),
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: AppSpace.xl),

        SectionHeader(title: l.requestParcelSection),
        AppCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (request.description.isNotEmpty) ...[
                Text(request.description, style: text.bodyMedium),
                const SizedBox(height: AppSpace.md),
              ],
              DetailRow(
                label: l.requestCategory,
                value: Text(itemCategoryLabel(l, request.category)),
              ),
              // Documents have no weight of their own; the category row says
              // what they are.
              if (request.category != ItemCategory.documents)
                DetailRow(
                  label: l.requestWeight,
                  value: Text(formatWeight(context, request.actualWeightKg)),
                ),
              if (request.hasDimensions)
                DetailRow(
                  label: l.requestDimensions,
                  value: Text(
                    formatDimensions(
                      context,
                      request.lengthCm,
                      request.widthCm,
                      request.heightCm,
                    ),
                  ),
                ),
              if (declared != null)
                DetailRow(
                  label: l.requestDeclaredValue,
                  value: MoneyText(
                    declared,
                    semanticPrefix: l.requestDeclaredValue,
                  ),
                ),
              DetailRow(
                label: l.requestFragile,
                value: Text(
                  request.fragile ? l.requestFragileYes : l.requestNotFragile,
                ),
                icon: request.fragile
                    ? Icons.warning_amber_rounded
                    : Icons.inventory_2_outlined,
              ),
              if (request.handlingNotes.isNotEmpty)
                DetailRow(
                  label: l.requestHandlingNotes,
                  value: Text(request.handlingNotes),
                ),
              // The required photograph of the item, shown rather than
              // counted. Phase 8F-B made one mandatory precisely so a
              // traveller can see what they are agreeing to carry, and a
              // requirement whose answer nobody can look at is not one.
              if (request.itemPhotoMediaId != null) ...[
                const SizedBox(height: AppSpace.md),
                _ItemPhoto(
                  requestId: request.id,
                  mediaId: request.itemPhotoMediaId!,
                ),
              ],
              // Anything beyond the required one is still only counted: the
              // media list carries an id, a type and a byte count, and each
              // URL costs its own signed round trip.
              if (request.media.length > 1)
                DetailRow(
                  label: l.requestPhotos,
                  value: Text(l.requestPhotoCount(request.media.length)),
                  icon: Icons.photo_library_outlined,
                ),
            ],
          ),
        ),
        const SizedBox(height: AppSpace.xl),

        SectionHeader(title: l.requestTimingSection),
        AppCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (request.readyWindowStart != null &&
                  request.readyWindowEnd != null)
                DetailRow(
                  label: l.requestReadyWindow,
                  value: _LocalTime(
                    value: LocaleFormats.range(
                      locale,
                      request.readyWindowStart!,
                      request.readyWindowEnd!,
                      zone: pickupZone,
                    ),
                    city: request.pickupPlace == null
                        ? ''
                        : placeLabel(request.pickupPlace!),
                    differs:
                        pickupZone != null &&
                        PlaceClock.differsFromDevice(
                          pickupZone,
                          request.readyWindowStart!,
                        ),
                  ),
                ),
              if (request.deadlineAt != null)
                DetailRow(
                  label: l.requestDeadline,
                  value: _LocalTime(
                    value: LocaleFormats.dateTime(
                      locale,
                      request.deadlineAt!,
                      zone: deliveryZone,
                    ),
                    city: request.deliveryPlace == null
                        ? ''
                        : placeLabel(request.deliveryPlace!),
                    differs:
                        deliveryZone != null &&
                        PlaceClock.differsFromDevice(
                          deliveryZone,
                          request.deadlineAt!,
                        ),
                  ),
                  emphasise: request.isExpired,
                ),
            ],
          ),
        ),
        const SizedBox(height: AppSpace.xl),

        if (reward != null) ...[
          SectionHeader(title: l.requestProposedReward),
          AppCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                MoneyHero(
                  amount: reward,
                  label: l.requestProposedReward,
                  caption: l.requestRewardIsIntent,
                ),
              ],
            ),
          ),
          const SizedBox(height: AppSpace.xl),
        ],

        // Unpaid, the request is invisible to travellers: Boost is bought for
        // a live request, so it waits for the deposit.
        if (request.status != RequestStatus.awaitingDeposit)
          Builder(
            builder: (context) {
              final pricing = ref
                  .watch(_requestPricingProvider(request.id))
                  .asData
                  ?.value;
              final boostAmount = pricing?.boost.amount ?? request.boostEur;
              final isBoosted = boostAmount != null && boostAmount.isPositive;
              final canEditBoost = pricing?.actions.canEditBoost ?? false;

              if (!isBoosted && !canEditBoost) return const SizedBox.shrink();

              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SectionHeader(title: l.boostSectionTitle),
                  AppCard(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        if (isBoosted) ...[
                          // "Active Boost: €5.00" and a pill that repeats the
                          // section title do not fit side by side in any of the
                          // three languages — this row overflowed by 211 points
                          // in English at 411 wide. The amount is the sentence
                          // worth reading, so it takes the room and wraps; the
                          // pill keeps its natural width.
                          Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Expanded(
                                child: Text(
                                  l.boostCurrentActive(
                                    boostAmount.format(locale),
                                  ),
                                  style: text.titleMedium?.copyWith(
                                    fontWeight: FontWeight.bold,
                                    color: c.brandInk,
                                  ),
                                ),
                              ),
                              const SizedBox(width: AppSpace.sm),
                              StatusPill(
                                label: l.boostSectionTitle,
                                tone: StatusTone.good,
                                icon: Icons.rocket_launch_rounded,
                                compact: true,
                              ),
                            ],
                          ),
                          const SizedBox(height: AppSpace.xs),
                          Text(
                            l.boostExplainer,
                            style: text.bodySmall?.copyWith(
                              color: c.textSecondary,
                            ),
                          ),
                          const SizedBox(height: AppSpace.md),
                        ] else ...[
                          // Boost is no longer offered while the request is
                          // being written (J7A), so this card is the first time
                          // the sender meets it. It says why it is appearing
                          // now — the request is live — rather than assuming
                          // they turned it down earlier.
                          Text(
                            l.boostPostPublicationOnly,
                            style: text.bodyMedium,
                          ),
                          const SizedBox(height: AppSpace.xs),
                          Text(
                            l.boostExplainer,
                            style: text.bodySmall?.copyWith(
                              color: c.textSecondary,
                            ),
                          ),
                          const SizedBox(height: AppSpace.md),
                        ],
                        if (canEditBoost)
                          AppButton(
                            label: isBoosted
                                ? l.boostEditAction
                                : l.boostAddAction,
                            variant: isBoosted
                                ? AppButtonVariant.secondary
                                : AppButtonVariant.primary,
                            icon: Icons.rocket_launch_outlined,
                            onPressed: () => context.pushNamed(
                              Routes.requestBoost,
                              pathParameters: {'id': '${request.id}'},
                            ),
                          )
                        else if (isBoosted)
                          Text(
                            l.boostNotEditable,
                            style: text.bodySmall?.copyWith(
                              color: c.textTertiary,
                            ),
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(height: AppSpace.xl),
                ],
              );
            },
          ),

        if (request.status != RequestStatus.awaitingDeposit)
          _MatchesSection(requestId: request.id),

        if (request.status.isCancellableAsRequest) ...[
          const SizedBox(height: AppSpace.xxl),
          AppButton(
            label: l.requestCancelAction,
            variant: AppButtonVariant.destructive,
            icon: Icons.cancel_outlined,
            isLoading: _cancelling,
            onPressed: () => _cancel(request),
          ),
        ],
      ],
    );
  }

  Widget? _footer(BuildContext context, L l, DeliveryRequest request) =>
      switch (request.status) {
        RequestStatus.awaitingDeposit => _depositFooter(context, l, request),
        RequestStatus.open => Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            AppButton(
              label: l.requestFindTravelers,
              icon: Icons.travel_explore_rounded,
              onPressed: () => context.openDiscovery(request.id),
            ),
            const SizedBox(height: AppSpace.sm),
            // The post-publication entry point, and after J7A the *only* one:
            // a sender who wants their parcel looked at harder never meets
            // Boost until the request is open. It stays in the footer beside
            // Find travelers rather than only in the card above, which scrolls
            // away — this is where the sender is when they decide the request
            // is not moving.
            AppButton(
              label: request.isBoosted ? l.boostEditAction : l.boostAddAction,
              variant: AppButtonVariant.secondary,
              icon: Icons.rocket_launch_outlined,
              onPressed: () => context.openBoost(request.id),
            ),
          ],
        ),
        _ => null,
      };

  /// Unpaid requests only: a sender who already started paying is told to
  /// continue that payment rather than start one.
  Widget _depositFooter(BuildContext context, L l, DeliveryRequest request) {
    final order = ref
        .watch(postingDepositProvider(request.id))
        .asData
        ?.value
        .order;
    final resumable = order?.checkoutState == CheckoutState.resumable;
    return AppButton(
      label: resumable ? l.paymentContinueAction : l.requestPayDepositAction,
      icon: Icons.account_balance_wallet_rounded,
      onPressed: () => context.openDeposit(request.id),
    );
  }

  String _placeLabel(AppLocation place) =>
      place.isExact ? place.displayLabel : place.coarseLabel;
}

// ---------------------------------------------------------------------------
// Matches
// ---------------------------------------------------------------------------

/// Travellers this request has been proposed to.
///
/// Shown once the request is published, including finished ones: "who did I
/// approach and what came of it" is exactly the question a sender asks about a
/// request that went nowhere. Unpaid, the request is invisible to travellers,
/// so there is nobody to list.
class _MatchesSection extends ConsumerWidget {
  const _MatchesSection({required this.requestId});

  final int requestId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = L.of(context);
    final account = ref.watch(accountProvider);
    final matches = ref.watch(matchesProvider);

    if (account == null) return const SizedBox.shrink();

    return AsyncView<List<Match>>(
      value: matches,
      onRetry: () => ref.invalidate(matchesProvider),
      loading: () => const SkeletonCardList(count: 1),
      error: (error) => InlineFailure(
        error: error,
        onRetry: () => ref.invalidate(matchesProvider),
      ),
      data: (all) {
        final mine = all
            .where((m) => m.parcelId == requestId)
            .toList(growable: false);

        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SectionHeader(title: l.requestMatchesSection),
            if (mine.isEmpty)
              AppEmptyState(
                title: l.requestNoMatchesYet,
                body: l.discoveryEmptyTravelersBody,
                icon: Icons.handshake_outlined,
                compact: true,
              )
            else
              for (final match in mine) ...[
                _MatchRow(match: match, viewerId: account.id),
                const SizedBox(height: AppSpace.md),
              ],
          ],
        );
      },
    );
  }
}

class _MatchRow extends StatelessWidget {
  const _MatchRow({required this.match, required this.viewerId});

  final Match match;
  final int viewerId;

  @override
  Widget build(BuildContext context) {
    final l = L.of(context);
    final c = context.colors;
    final text = Theme.of(context).textTheme;

    final offer = match.latestOffer;
    final awaitsMe = match.awaitsViewer(viewerId);
    final copy = offer == null ? null : offerStatusCopy(context, offer.status);

    return AppCard(
      onTap: () => context.openNegotiation(match.id),
      accent: awaitsMe ? StatusTone.action : null,
      semanticLabel: match.counterpartyName(viewerId),
      child: Row(
        children: [
          AppAvatar(
            initials: initialsFor(match.counterpartyName(viewerId)),
            name: match.counterpartyName(viewerId),
            photo: match.counterpartyPhoto(viewerId),
            size: 32,
          ),
          const SizedBox(width: AppSpace.md),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  match.counterpartyName(viewerId),
                  style: text.titleSmall,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                if (offer != null) ...[
                  const SizedBox(height: AppSpace.xs),
                  OfferDeadline(offer: offer, viewerId: viewerId, dense: true),
                ],
                if (offer?.senderTotal != null) ...[
                  const SizedBox(height: AppSpace.xs),
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          l.moneyYouPay,
                          style: text.bodySmall?.copyWith(
                            color: c.textSecondary,
                          ),
                        ),
                      ),
                      const SizedBox(width: AppSpace.md),
                      MoneyText(
                        offer!.senderTotal!,
                        semanticPrefix: l.moneyYouPay,
                        size: 14,
                        color: c.textSecondary,
                      ),
                    ],
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(width: AppSpace.sm),
          if (awaitsMe)
            StatusPill(
              label: l.offerAwaitingYou,
              tone: StatusTone.action,
              icon: Icons.reply_rounded,
              compact: true,
            )
          else if (copy != null)
            StatusPill(
              label: copy.label,
              tone: copy.tone,
              icon: copy.icon,
              compact: true,
            ),
        ],
      ),
    );
  }
}

/// A formatted time, with "Local time in {city}" beneath it when that city's
/// clock is not the phone's.
class _LocalTime extends StatelessWidget {
  const _LocalTime({
    required this.value,
    required this.city,
    required this.differs,
  });

  final String value;
  final String city;
  final bool differs;

  @override
  Widget build(BuildContext context) {
    if (!differs) return Text(value);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        Text(value),
        Text(
          L.of(context).journeyLocalTime(city),
          style: Theme.of(
            context,
          ).textTheme.bodySmall?.copyWith(color: context.colors.textTertiary),
        ),
      ],
    );
  }
}

/// The item photograph, fetched through a signed URL that expires in minutes.
///
/// The URL is asked for when the image is about to be drawn rather than
/// carried on the request payload, because a link that outlives the screen is
/// a link that has stopped working by the time anyone follows it.
class _ItemPhoto extends ConsumerWidget {
  const _ItemPhoto({required this.requestId, required this.mediaId});

  final int requestId;
  final int mediaId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = L.of(context);
    final c = context.colors;
    final url = ref.watch(
      parcelPhotoUrlProvider((requestId: requestId, mediaId: mediaId)),
    );

    return Semantics(
      image: true,
      label: l.requestItemPhoto,
      child: ExcludeSemantics(
        child: ClipRRect(
          borderRadius: AppRadius.rMd,
          child: Container(
            height: 200,
            width: double.infinity,
            color: c.surfaceSunken,
            child: url.when(
              loading: () => const Center(
                child: SizedBox(
                  width: 24,
                  height: 24,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
              ),
              // A photo that will not load is a fact worth stating plainly.
              // Retrying is one tap, because the usual cause is a signed URL
              // that expired while the screen sat open.
              error: (_, _) => Center(
                child: AppButton(
                  label: l.actionRetry,
                  variant: AppButtonVariant.tertiary,
                  icon: Icons.refresh_rounded,
                  expand: false,
                  onPressed: () => ref.invalidate(
                    parcelPhotoUrlProvider((
                      requestId: requestId,
                      mediaId: mediaId,
                    )),
                  ),
                ),
              ),
              // Decoded at the width it is drawn, not at the upload's full
              // resolution: a 2048 px photo is ~12 MB of pixels in memory
              // for a 200 dp strip.
              data: (value) => LayoutBuilder(
                builder: (context, constraints) => Image.network(
                  value,
                  fit: BoxFit.cover,
                  cacheWidth: decodeWidthFor(context, constraints.maxWidth),
                  errorBuilder: (_, _, _) => Center(
                    child: Icon(
                      Icons.image_not_supported_outlined,
                      color: c.textTertiary,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
