/// Find Travelers — Senders browsing travellers going their way.
///
/// Every candidate on this screen is a **server verdict** from the frozen J4
/// contract `GET /api/matches/find-travelers`. The client does not rank, does
/// not filter, does not score, does not classify fit and does not price. It
/// renders what arrived.
///
/// Key UX requirements (ShipTrip J5):
/// - Compact, route-first candidate cards (~155dp UX target, ~3-4 visible on 390x844).
/// - Reusable inline route visualization preserving strict semantic travel order in RTL.
/// - Authoritative server actions for both `view_journey` and `propose_offer`.
/// - Match explanation sheet ("Why this trip fits") rendering backend match reasons.
/// - Redesigned proposal sheet displaying base reward, Additive Boost, and total reward.
/// - Safe state handling for `results`, `no_candidates`, `request_ineligible`, and errors.
library;

import 'dart:async';

import 'package:dio/dio.dart' show CancelToken;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/legacy.dart' show ChangeNotifierProvider;

import '../../core/format/sentences.dart';
import '../../app/app_state.dart';
import '../../app/router.dart';
import '../../core/api/api_exception.dart';
import '../../core/api/error_codes.dart';
import '../../core/format/locale_formats.dart';
import '../../core/time/place_clock.dart';
import '../../data/repositories.dart';
import '../../design/components/feedback.dart';
import '../../design/components/navigation.dart';
import '../../design/components/primitives.dart';
import '../../design/components/route.dart';
import '../../design/components/sheets.dart';
import '../../design/components/status.dart';
import '../../design/components/trip.dart';
import '../../design/layout/app_scaffold.dart';
import '../../design/tokens.dart';
import '../../domain/delivery_request.dart' show ItemCategory;
import '../../domain/find_travelers.dart';
import '../../domain/public_discovery.dart' show ListingTarget;
import '../../l10n/app_localizations.dart';
import '../auth/email_gate.dart';
import '../common/delivery_card.dart' show ParcelThumb;
import '../common/formatters.dart' show formatRating, formatWeight, routeWords;
import '../common/listing_safety.dart';
import '../common/next_step.dart' show Perspective;
import '../common/parcel_context.dart';
import '../common/partial_match.dart';
import '../common/traveler_candidate_card.dart';
import '../common/trip_details.dart';
import 'request_dates_sheet.dart';
import 'request_labels.dart' show itemCategoryLabel;
import '../discovery/discovery_actions.dart' show rejectionReasons;

// ---------------------------------------------------------------------------
// State Management
// ---------------------------------------------------------------------------

@immutable
class FindTravelersState {
  const FindTravelersState({
    required this.requestId,
    this.sort = 'best_match',
    this.page,
    this.candidates = const [],
    this.requestSummary,
    this.envelopeState = DiscoveryState.results,
    this.ineligibleReason,
    this.requestStatus,
    this.isLoadingMore = false,
    this.paginationError,
  });

  final int requestId;
  final String sort;
  final FindTravelersPage? page;
  final List<TravelerCandidate> candidates;
  final DiscoveryRequestSummary? requestSummary;
  final DiscoveryState envelopeState;
  final IneligibleReason? ineligibleReason;
  final String? requestStatus;
  final bool isLoadingMore;
  final Object? paginationError;

  bool get hasMore => page?.page.hasMore ?? false;
  int? get nextOffset => page?.page.nextOffset;
  int get total => page?.page.total ?? candidates.length;

  FindTravelersState copyWith({
    String? sort,
    FindTravelersPage? page,
    List<TravelerCandidate>? candidates,
    DiscoveryRequestSummary? requestSummary,
    DiscoveryState? envelopeState,
    IneligibleReason? ineligibleReason,
    String? requestStatus,
    bool? isLoadingMore,
    Object? paginationError,
    bool clearPaginationError = false,
  }) {
    return FindTravelersState(
      requestId: requestId,
      sort: sort ?? this.sort,
      page: page ?? this.page,
      candidates: candidates ?? this.candidates,
      requestSummary: requestSummary ?? this.requestSummary,
      envelopeState: envelopeState ?? this.envelopeState,
      ineligibleReason: ineligibleReason ?? this.ineligibleReason,
      requestStatus: requestStatus ?? this.requestStatus,
      isLoadingMore: isLoadingMore ?? this.isLoadingMore,
      paginationError: clearPaginationError
          ? null
          : (paginationError ?? this.paginationError),
    );
  }
}

class FindTravelersController extends ChangeNotifier {
  FindTravelersController({required this.requestId, required this.repository}) {
    loadInitial();
  }

  final int requestId;
  final MatchingRepository repository;

  bool isLoading = true;
  Object? initialError;
  FindTravelersState? state;
  int _queryGeneration = 0;
  String _requestedSort = 'best_match';

  /// The order asked for, which the list follows once it is read.
  String get sort => _requestedSort;

  /// The first-page read in flight, and the next-page one. A new query
  /// cancels both; the generation guards still decide what may land, since a
  /// response can arrive before its cancellation does (K5).
  CancelToken? _queryRead;
  CancelToken? _pageRead;

  CancelToken _supersede() {
    _queryRead?.cancel();
    _pageRead?.cancel();
    return _queryRead = CancelToken();
  }

  @override
  void dispose() {
    // The screen is gone: drop its reads, and make every pending response
    // stale so none of them notifies a disposed controller.
    _queryGeneration++;
    _queryRead?.cancel();
    _pageRead?.cancel();
    super.dispose();
  }

  Future<void> loadInitial() async {
    final generation = ++_queryGeneration;
    final cancel = _supersede();
    isLoading = true;
    initialError = null;
    notifyListeners();

    try {
      final response = await repository.findTravelers(
        parcelId: requestId,
        limit: 10,
        offset: 0,
        sort: 'best_match',
        cancelToken: cancel,
      );
      if (generation != _queryGeneration) return;
      state = FindTravelersState(
        requestId: requestId,
        sort: response.sort.isEmpty ? 'best_match' : response.sort,
        page: response,
        candidates: response.candidates,
        requestSummary: response.request,
        envelopeState: response.state,
        ineligibleReason: response.reason,
        requestStatus: response.requestStatus,
      );
      _requestedSort = state!.sort;
    } catch (error) {
      if (generation != _queryGeneration) return;
      initialError = error;
    } finally {
      if (generation == _queryGeneration) {
        isLoading = false;
        notifyListeners();
      }
    }
  }

  Future<void> refresh() async {
    final generation = ++_queryGeneration;
    final cancel = _supersede();
    final sort = _requestedSort;
    isLoading = false;
    if (state?.isLoadingMore == true) {
      state = state!.copyWith(isLoadingMore: false);
      notifyListeners();
    }
    try {
      final response = await repository.findTravelers(
        parcelId: requestId,
        limit: 10,
        offset: 0,
        sort: sort,
        cancelToken: cancel,
      );
      if (generation != _queryGeneration) return;
      state = FindTravelersState(
        requestId: requestId,
        sort: response.sort.isEmpty ? sort : response.sort,
        page: response,
        candidates: response.candidates,
        requestSummary: response.request,
        envelopeState: response.state,
        ineligibleReason: response.reason,
        requestStatus: response.requestStatus,
      );
      initialError = null;
    } catch (error) {
      if (generation != _queryGeneration) return;
      if (state == null) {
        initialError = error;
      }
      // Retain existing results on refresh failure
    } finally {
      if (generation == _queryGeneration) notifyListeners();
    }
  }

  Future<void> setSort(String newSort) async {
    final current = state;
    if (current == null || (current.sort == newSort && !isLoading)) return;

    final generation = ++_queryGeneration;
    final cancel = _supersede();
    _requestedSort = newSort;
    isLoading = true;
    if (current.isLoadingMore) {
      state = current.copyWith(isLoadingMore: false);
    }
    notifyListeners();

    try {
      final response = await repository.findTravelers(
        parcelId: requestId,
        limit: 10,
        offset: 0,
        sort: newSort,
        cancelToken: cancel,
      );
      if (generation != _queryGeneration) return;
      state = FindTravelersState(
        requestId: requestId,
        sort: newSort,
        page: response,
        candidates: response.candidates,
        requestSummary: response.request,
        envelopeState: response.state,
        ineligibleReason: response.reason,
        requestStatus: response.requestStatus,
      );
      initialError = null;
    } catch (error) {
      if (generation != _queryGeneration) return;
      initialError = error;
    } finally {
      if (generation == _queryGeneration) {
        isLoading = false;
        notifyListeners();
      }
    }
  }

  Future<void> loadMore() async {
    final current = state;
    if (current == null ||
        current.isLoadingMore ||
        !current.hasMore ||
        current.nextOffset == null) {
      return;
    }

    final generation = _queryGeneration;
    _pageRead?.cancel();
    final cancel = _pageRead = CancelToken();
    final loadingState = current.copyWith(
      isLoadingMore: true,
      clearPaginationError: true,
    );
    state = loadingState;
    notifyListeners();

    try {
      final response = await repository.findTravelers(
        parcelId: requestId,
        limit: 10,
        offset: current.nextOffset,
        sort: current.sort,
        cancelToken: cancel,
      );

      if (generation != _queryGeneration || !identical(state, loadingState)) {
        return;
      }

      final existingIds = current.candidates.map((c) => c.journeyId).toSet();
      final deduplicatedNew = response.candidates
          .where((c) => !existingIds.contains(c.journeyId))
          .toList();

      state = current.copyWith(
        page: response,
        candidates: [...current.candidates, ...deduplicatedNew],
        requestSummary: response.request ?? current.requestSummary,
        isLoadingMore: false,
      );
    } catch (error) {
      if (generation != _queryGeneration || !identical(state, loadingState)) {
        return;
      }
      state = current.copyWith(isLoadingMore: false, paginationError: error);
    } finally {
      if (generation == _queryGeneration) notifyListeners();
    }
  }
}

final findTravelersControllerProvider = ChangeNotifierProvider.autoDispose
    .family<FindTravelersController, int>((ref, requestId) {
      return FindTravelersController(
        requestId: requestId,
        repository: ref.watch(matchingRepositoryProvider),
      );
    });

// ---------------------------------------------------------------------------
// Screen
// ---------------------------------------------------------------------------

class DiscoveryScreen extends ConsumerStatefulWidget {
  const DiscoveryScreen({
    required this.requestId,
    this.focusJourneyId,
    super.key,
  });

  final int requestId;

  /// A trip to put in focus: opened from Browse, or named by an "I can carry
  /// this" notification. Its card opens as soon as the list holds it. If the
  /// whole list is read and it is not there, the screen says why, using the
  /// server's own verdict for the pair, and leaves the list as it is.
  final int? focusJourneyId;

  @override
  ConsumerState<DiscoveryScreen> createState() => _DiscoveryScreenState();
}

class _DiscoveryScreenState extends ConsumerState<DiscoveryScreen> {
  int get requestId => widget.requestId;

  /// The ask just sent from this screen, named so the sender sees who has it
  /// and by when. Null until one is sent.
  ({String name, DateTime? deadline})? _askSent;

  /// The focus has been dealt with: opened, or explained.
  bool _focusDone = false;

  /// Why the focused trip is not in the list, as the server's machine codes.
  /// Null until it has been asked; empty when the server gave none.
  List<String>? _focusMissingCodes;

  /// Optimistic local value after the sender flips the traveler-alerts switch.
  bool? _alertsOverride;
  bool _alertsBusy = false;

  Future<void> _toggleAlerts(bool on, bool previous) async {
    if (_alertsBusy) return;
    setState(() {
      _alertsBusy = true;
      _alertsOverride = on;
    });
    try {
      final saved = await ref
          .read(requestRepositoryProvider)
          .setTravelerAlerts(requestId, on: on);
      if (!mounted) return;
      setState(() => _alertsOverride = saved);
    } on Object catch (error) {
      if (!mounted) return;
      setState(() => _alertsOverride = previous);
      AppSnack.failure(context, error);
    } finally {
      if (mounted) setState(() => _alertsBusy = false);
    }
  }

  /// Looks for the focused trip in what has been read so far. One step per
  /// frame: open it if it is there, read the next page if there is one, and
  /// explain its absence when the list is exhausted.
  void _resolveFocus(FindTravelersController controller) {
    final focus = widget.focusJourneyId;
    final state = controller.state;
    if (focus == null || _focusDone || state == null || controller.isLoading) {
      return;
    }

    final found = state.candidates
        .where((candidate) => candidate.journeyId == focus)
        .firstOrNull;
    if (found != null) {
      _focusDone = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) unawaited(_openTripDetail(context, ref, found, state));
      });
      return;
    }

    final canReadMore =
        state.envelopeState == DiscoveryState.results &&
        state.hasMore &&
        state.paginationError == null;
    if (canReadMore) {
      if (!state.isLoadingMore) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) unawaited(controller.loadMore());
        });
      }
      return;
    }

    _focusDone = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(_explainMissingFocus(focus));
    });
  }

  Future<void> _explainMissingFocus(int journeyId) async {
    List<String> codes = const [];
    try {
      await ref
          .read(matchingRepositoryProvider)
          .quote(parcelId: requestId, journeyId: journeyId);
    } on ApiException catch (error) {
      if (error.code == ApiErrorCode.incompatibleCandidate) {
        codes = error.stringListExtra('rejection_codes');
      }
    }
    if (!mounted) return;
    setState(() => _focusMissingCodes = codes);
  }

  @override
  Widget build(BuildContext context) {
    final l = L.of(context);
    final locale = Localizations.localeOf(context);
    final controller = ref.watch(findTravelersControllerProvider(requestId));
    _resolveFocus(controller);

    final state = controller.state;
    final settled = !controller.isLoading ? state : null;
    final listed =
        settled != null &&
        settled.candidates.isNotEmpty &&
        (settled.envelopeState == DiscoveryState.results ||
            settled.envelopeState == DiscoveryState.unknown);
    final lead = listed ? settled.candidates.first : null;
    final isDirectLead = lead != null && lead.isDirect;
    final summary = settled?.requestSummary;
    final serverAlerts = summary?.travelerAlerts;
    final alerts = serverAlerts == null
        ? null
        : (_alertsOverride ?? serverAlerts);
    final (topTitle, topSubtitle) = _topBarCopy(
      l,
      locale,
      settled,
      lead,
      listed: listed,
    );
    final footer = lead == null
        ? null
        : _footer(context, ref, l, settled!, lead);
    final alertsTitle =
        lead != null &&
            !isDirectLead &&
            partialLeadKind(lead, summary) == PartialLeadKind.delivery &&
            (placeLabel(summary?.deliveryPlace) ?? '').isNotEmpty
        ? l.findTravelersOrWait(placeLabel(summary?.deliveryPlace)!)
        : l.findTravelersAlertTitle;

    return AppScaffold(
      topBar: AppTopBar(
        title: topTitle,
        subtitle: topSubtitle,
        showBack: true,
        actions: [
          if (state != null && (listed || controller.isLoading))
            _SortAction(
              current: controller.sort,
              onChanged: controller.setSort,
            ),
        ],
      ),
      footer: footer,
      body: Builder(
        builder: (context) {
          if (controller.isLoading) {
            return ListView(
              padding: AppScrollPadding.page(context),
              children: const [_LoadingSkeleton()],
            );
          }

          if (controller.initialError != null && controller.state == null) {
            return Center(
              child: Padding(
                padding: AppScrollPadding.page(context),
                child: AppErrorState(
                  error: controller.initialError!,
                  onRetry: () => controller.refresh(),
                ),
              ),
            );
          }

          final state = controller.state;
          if (state == null) {
            return const SizedBox.shrink();
          }

          final header = _header(
            context,
            l,
            state,
            showParcel: state.envelopeState == DiscoveryState.requestIneligible,
          );
          return switch (state.envelopeState) {
            DiscoveryState.requestIneligible => _IneligibleView(
              requestId: requestId,
              reason: state.ineligibleReason,
              header: header,
            ),
            DiscoveryState.results || DiscoveryState.unknown
                when state.candidates.isNotEmpty =>
              _CandidateListView(
                state: state,
                header: header,
                hasFooter: footer != null,
                alerts: !isDirectLead ? alerts : null,
                alertsBusy: _alertsBusy,
                alertsTitle: alertsTitle,
                onToggleAlerts: alerts == null
                    ? null
                    : (on) => _toggleAlerts(on, alerts),
                onRefresh: () => controller.refresh(),
                onLoadMore: () => controller.loadMore(),
                onCandidateTap: (candidate) =>
                    _openTripDetail(context, ref, candidate, state),
              ),
            _ => _NoCandidatesView(
              requestId: requestId,
              summary: state.requestSummary,
              header: header,
              alerts: alerts,
              alertsBusy: _alertsBusy,
              onToggleAlerts: alerts == null
                  ? null
                  : (on) => _toggleAlerts(on, alerts),
              onExtendDeadline: () =>
                  _openExtendDeadline(context, ref, state.requestSummary),
              onRefresh: () => controller.refresh(),
            ),
          };
        },
      ),
    );
  }

  (String, String?) _topBarCopy(
    L l,
    Locale locale,
    FindTravelersState? settled,
    TravelerCandidate? lead, {
    required bool listed,
  }) {
    if (settled == null) return (l.discoveryTravelersTitle, null);
    if (!listed) {
      return settled.envelopeState == DiscoveryState.requestIneligible
          ? (l.discoveryTravelersTitle, null)
          : (l.findTravelersNobodyTitle, l.findTravelersNobodySubtitle);
    }
    final summary = settled.requestSummary;
    final name = lead!.traveler.displayName.trim();
    if (lead.isDirect) {
      final from = placeLabel(summary?.pickupPlace);
      final to = placeLabel(summary?.deliveryPlace);
      final subtitle = from != null && to != null
          ? l.findTravelersAsAsked(routeWords(locale, from, to))
          : null;
      return (
        name.isEmpty
            ? l.discoveryTravelersTitle
            : l.findTravelersCanTakeIt(name),
        subtitle,
      );
    }
    final kind = partialLeadKind(lead, summary);
    final newDelivery = placeLabel(lead.routeDifference?.delivery?.place);
    final oldDelivery = placeLabel(summary?.deliveryPlace);
    final newPickup = placeLabel(lead.routeDifference?.pickup?.place);
    final title = name.isEmpty
        ? l.discoveryTravelersTitle
        : switch (kind) {
            PartialLeadKind.delivery => placeSentence(
              l.findTravelersCanTakeItTo(name, newDelivery!),
            ),
            PartialLeadKind.pickup => placeSentence(
              l.findTravelersCanTakeItFrom(name, newPickup!),
            ),
            PartialLeadKind.dates => l.findTravelersCanTakeItOtherDates(name),
            PartialLeadKind.mixed => l.findTravelersCanTakeItChanges(name),
          };
    final subtitle = kind == PartialLeadKind.delivery && oldDelivery != null
        ? placeSentence(l.findTravelersNoOneToYet(oldDelivery))
        : l.findTravelersNoOneFitsYet;
    return (title, subtitle);
  }

  Widget? _footer(
    BuildContext context,
    WidgetRef ref,
    L l,
    FindTravelersState state,
    TravelerCandidate lead,
  ) {
    final name = lead.traveler.displayName.trim();
    final canUpdate =
        !lead.isDirect &&
        lead.can(CandidateAction.updateParcel) &&
        (lead.parcelUpdate?.isNotEmpty ?? false);
    if (canUpdate) {
      return Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          AppButton(
            label: updateParcelButtonLabel(l, lead),
            onPressed: () => _openUpdateParcel(context, ref, lead, state),
          ),
          if (name.isNotEmpty) ...[
            const SizedBox(height: AppSpace.sm),
            Text(
              l.findTravelersUpdateCaption(name),
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                color: context.colors.textSecondary,
              ),
            ),
          ],
        ],
      );
    }
    if (lead.can(CandidateAction.proposeOffer)) {
      return AppButton(
        label: name.isEmpty ? l.offerProposeTitle : l.findTravelersAsk(name),
        onPressed: () =>
            _openProposeSheet(context, ref, lead, state.requestSummary),
      );
    }
    if (lead.can(CandidateAction.viewOffer) &&
        lead.negotiation?.matchId != null) {
      return AppButton(
        label: l.discoveryViewOffer,
        onPressed: () => context.openNegotiation(lead.negotiation!.matchId!),
      );
    }
    return null;
  }

  Future<void> _openExtendDeadline(
    BuildContext context,
    WidgetRef ref,
    DiscoveryRequestSummary? summary,
  ) async {
    final updated = await Navigator.of(context).push<bool>(
      MaterialPageRoute<bool>(
        builder: (_) => RequestDatesSheet(
          requestId: requestId,
          initialReadyStart: summary?.readyWindowStart,
          initialReadyEnd: summary?.readyWindowEnd,
          initialDeadline: summary?.deadlineAt,
          pickupZone: summary?.pickupPlace?.timeZone,
          deliveryZone: summary?.deliveryPlace?.timeZone,
          pickupCity: summary?.pickupPlace?.name,
          deliveryCity: summary?.deliveryPlace?.name,
        ),
      ),
    );
    if (updated != true || !context.mounted) return;
    refreshVolatileState(ref);
    await ref.read(findTravelersControllerProvider(requestId)).refresh();
    if (context.mounted) {
      AppSnack.success(context, L.of(context).updateParcelDone);
    }
  }

  /// What scrolls above the results: why a trip that was asked for is not
  /// there, the ask just sent, and the parcel when no traveler speaks for the
  /// page.
  List<Widget> _header(
    BuildContext context,
    L l,
    FindTravelersState state, {
    required bool showParcel,
  }) {
    final summary = state.requestSummary;
    final sent = _askSent;
    final missing = _focusMissingCodes;
    final reasons = missing == null
        ? const <String>[]
        : rejectionReasons(l, missing);
    final locale = Localizations.localeOf(context);
    return [
      if (missing != null) ...[
        InfoNotice(
          title: l.focusTripMissingTitle,
          message: reasons.isEmpty
              ? l.focusTripMissingBody
              : reasons.map((reason) => '• $reason').join('\n'),
          tone: StatusTone.waiting,
          icon: Icons.info_outline_rounded,
        ),
        const SizedBox(height: AppSpace.md),
      ],
      if (sent != null) ...[
        InfoNotice(
          key: const ValueKey('find-travelers-ask-sent'),
          message: sent.deadline == null
              ? personSentence(l.findTravelersAskSentNoDeadline(sent.name))
              : personSentence(
                  l.findTravelersAskSent(
                    sent.name,
                    LocaleFormats.dateTime(locale, sent.deadline!),
                  ),
                ),
          tone: StatusTone.good,
          icon: Icons.outbox_rounded,
        ),
        const SizedBox(height: AppSpace.md),
      ],
      if (showParcel && summary != null) ...[
        ParcelContextHeader(
          perspective: Perspective.sending,
          title: _parcelTitle(l, summary),
          category: summary.category,
          fromLabel: placeLabel(summary.pickupPlace),
          toLabel: placeLabel(summary.deliveryPlace),
          weightKg: summary.actualWeightKg ?? summary.chargeableWeightKg,
          compact: true,
        ),
        const SizedBox(height: AppSpace.md),
      ],
    ];
  }

  Future<void> _openTripDetail(
    BuildContext context,
    WidgetRef ref,
    TravelerCandidate candidate,
    FindTravelersState state,
  ) async {
    // Authoritative check: view_journey action must be available
    if (!candidate.can(CandidateAction.viewJourney)) return;

    // The trip page closes before the next sheet opens, so sending an offer
    // and returning does not land back on a stale propose button.
    final result = await Navigator.of(context).push<_TripSheetResult>(
      MaterialPageRoute<_TripSheetResult>(
        builder: (_) => _TripDetailPage(
          candidate: candidate,
          requestSummary: state.requestSummary,
          requestId: requestId,
          // The blocked traveler disappears from this list; re-read it so the
          // sender is not left with a row the server no longer shows.
          onBlocked: () =>
              ref.read(findTravelersControllerProvider(requestId)).refresh(),
        ),
      ),
    );

    if (result == null || !context.mounted) return;

    if (result == _TripSheetResult.viewOffer) {
      final matchId = candidate.negotiation?.matchId;
      if (matchId != null) context.openNegotiation(matchId);
      return;
    }

    if (result == _TripSheetResult.propose) {
      await _openProposeSheet(context, ref, candidate, state.requestSummary);
      return;
    }

    await _openUpdateParcel(context, ref, candidate, state);
  }

  Future<void> _openUpdateParcel(
    BuildContext context,
    WidgetRef ref,
    TravelerCandidate candidate,
    FindTravelersState state,
  ) async {
    final updated = await showAppSheet<bool>(
      context,
      builder: (sheetContext) => _UpdateParcelSheet(
        candidate: candidate,
        requestSummary: state.requestSummary,
        requestId: requestId,
      ),
    );
    if (updated != true || !context.mounted) return;

    // The server accepted the change: re-read the list before offering
    // anything, because the trip the sheet was opened for may have moved.
    refreshVolatileState(ref);
    final controller = ref.read(findTravelersControllerProvider(requestId));
    await controller.refresh();
    if (!context.mounted) return;
    AppSnack.success(context, L.of(context).updateParcelDone);

    final updatedRow = controller.state?.candidates
        .where((row) => row.journeyId == candidate.journeyId)
        .firstOrNull;
    if (updatedRow != null && updatedRow.can(CandidateAction.proposeOffer)) {
      await _openProposeSheet(
        context,
        ref,
        updatedRow,
        controller.state?.requestSummary,
      );
    }
  }

  Future<_ProposeOutcome?> _openProposeSheet(
    BuildContext context,
    WidgetRef ref,
    TravelerCandidate candidate,
    DiscoveryRequestSummary? requestSummary,
  ) async {
    // Authoritative check: propose_offer action must be available
    if (!candidate.can(CandidateAction.proposeOffer)) return null;

    final outcome = await showAppSheet<_ProposeOutcome>(
      context,
      builder: (sheetContext) =>
          _ProposeSheet(candidate: candidate, requestId: requestId),
    );

    if (outcome == null || !context.mounted) return null;

    if (outcome.staleCode != null) {
      ref.read(findTravelersControllerProvider(requestId)).refresh();
      return outcome;
    }

    final matchId = outcome.matchId;
    if (matchId != null) {
      await ref.read(findTravelersControllerProvider(requestId)).refresh();
      if (!context.mounted) return outcome;
      // Nothing was sent this time: an older request already waits there.
      if (outcome.alreadyPending) {
        AppSnack.info(context, L.of(context).discoveryOfferAlreadyPending);
        context.openNegotiation(matchId);
      } else {
        // The ask stays visible here, and the parcel now holds it too: the
        // volatile state was invalidated above and the row re-read carries
        // the waiting request.
        setState(
          () => _askSent = (
            name: candidate.traveler.displayName,
            deadline: outcome.expiresAt,
          ),
        );
      }
    }
    return outcome;
  }
}

// ---------------------------------------------------------------------------
// Candidate List View with Sorting and Pagination
// ---------------------------------------------------------------------------

class _CandidateListView extends StatelessWidget {
  const _CandidateListView({
    required this.state,
    required this.header,
    required this.hasFooter,
    required this.alerts,
    required this.alertsBusy,
    required this.alertsTitle,
    required this.onToggleAlerts,
    required this.onRefresh,
    required this.onLoadMore,
    required this.onCandidateTap,
  });

  final FindTravelersState state;
  final List<Widget> header;
  final bool hasFooter;
  final bool? alerts;
  final bool alertsBusy;
  final String alertsTitle;
  final ValueChanged<bool>? onToggleAlerts;
  final Future<void> Function() onRefresh;
  final VoidCallback onLoadMore;
  final ValueChanged<TravelerCandidate> onCandidateTap;

  @override
  Widget build(BuildContext context) {
    final l = L.of(context);

    // The server keeps every direct row before every partial row, across
    // pages, so the first partial row is where the section starts and stays.
    final firstPartial = state.candidates.indexWhere((c) => !c.isDirect);
    final leadIsDirect = state.candidates.first.isDirect;
    String partialHeading(TravelerCandidate candidate) {
      final codes = candidate.differences.toSet();
      final cityOnly =
          codes.isNotEmpty &&
          codes.every(
            (code) =>
                code == 'pickup_city_differs' ||
                code == 'delivery_city_differs',
          );
      return cityOnly
          ? l.findTravelersToAnotherCity
          : l.findTravelersWithChanges;
    }

    return RefreshIndicator(
      onRefresh: onRefresh,
      child: NotificationListener<ScrollNotification>(
        onNotification: (scrollInfo) {
          if (scrollInfo.metrics.pixels >=
                  scrollInfo.metrics.maxScrollExtent - 200 &&
              state.hasMore &&
              !state.isLoadingMore) {
            onLoadMore();
          }
          return false;
        },
        child: ListView.builder(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: hasFooter
              ? AppScrollPadding.pageWithFooter(context, top: AppSpace.sm)
              : AppScrollPadding.page(context, top: AppSpace.sm),
          itemCount: state.candidates.length + 2, // header + items + footer
          itemBuilder: (context, index) {
            if (index == 0) {
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: header,
              );
            }

            final candidateIndex = index - 1;
            if (candidateIndex == state.candidates.length) {
              return _ListFooter(
                hasMore: state.hasMore,
                isLoadingMore: state.isLoadingMore,
                error: state.paginationError,
                onRetry: onLoadMore,
                onShowMore: onLoadMore,
              );
            }

            final candidate = state.candidates[candidateIndex];
            final onTap = candidate.can(CandidateAction.viewJourney)
                ? () => onCandidateTap(candidate)
                : null;
            if (candidateIndex == 0) {
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  BestMatchCard(
                    candidate: candidate,
                    requestSummary: state.requestSummary,
                    onTap: onTap,
                  ),
                  if (!leadIsDirect &&
                      alerts != null &&
                      onToggleAlerts != null) ...[
                    const SizedBox(height: AppSpace.md),
                    AppCard(
                      padding: const EdgeInsets.symmetric(
                        horizontal: AppSpace.lg,
                      ),
                      child: Material(
                        type: MaterialType.transparency,
                        child: _AlertsSwitchTile(
                          title: alertsTitle,
                          subtitle: l.findTravelersOrWaitBody,
                          value: alerts!,
                          busy: alertsBusy,
                          onChanged: onToggleAlerts!,
                        ),
                      ),
                    ),
                  ],
                ],
              );
            }
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (candidateIndex == firstPartial && firstPartial > 0)
                  _SectionLabel(title: partialHeading(candidate))
                else if (candidateIndex == 1 && leadIsDirect)
                  _SectionLabel(title: l.findTravelersAlso)
                else if (candidateIndex == 1)
                  _SectionLabel(title: partialHeading(candidate)),
                TravelerCandidateCard(candidate: candidate, onTap: onTap),
                const SizedBox(height: AppSpace.md),
              ],
            );
          },
        ),
      ),
    );
  }
}

/// Names the rows under it: the others who fit, or the trips that need a
/// parcel change.
class _SectionLabel extends StatelessWidget {
  const _SectionLabel({required this.title});

  final String title;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final text = Theme.of(context).textTheme;

    return Padding(
      padding: const EdgeInsets.only(top: AppSpace.lg, bottom: AppSpace.sm),
      child: Semantics(
        header: true,
        child: Text(
          title,
          style: text.titleSmall?.copyWith(color: c.textSecondary),
        ),
      ),
    );
  }
}

class _AlertsSwitchTile extends StatelessWidget {
  const _AlertsSwitchTile({
    required this.title,
    required this.subtitle,
    required this.value,
    required this.busy,
    required this.onChanged,
  });

  final String title;
  final String subtitle;
  final bool value;
  final bool busy;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final text = Theme.of(context).textTheme;
    return SwitchListTile.adaptive(
      contentPadding: EdgeInsets.zero,
      secondary: Icon(Icons.notifications_none_rounded, color: c.textPrimary),
      title: Text(title, style: text.titleSmall),
      subtitle: Text(
        subtitle,
        style: text.bodyMedium?.copyWith(color: c.textSecondary),
      ),
      value: value,
      onChanged: busy ? null : onChanged,
    );
  }
}

String _parcelTitle(L l, DiscoveryRequestSummary summary) =>
    summary.title.trim().isNotEmpty
    ? summary.title.trim()
    : summary.category == ItemCategory.unknown
    ? l.parcelFallbackName
    : itemCategoryLabel(l, summary.category);

/// The order the server lists travelers in, as one quiet word at the end of
/// the bar.
class _SortAction extends StatelessWidget {
  const _SortAction({required this.current, required this.onChanged});

  final String current;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) {
    final l = L.of(context);
    final orders = {
      'best_match': l.findTravelersSortBestMatch,
      'soonest_departure': l.findTravelersSortSoonest,
    };
    return PopupMenuButton<String>(
      initialValue: current,
      tooltip: l.findTravelersSort,
      onSelected: onChanged,
      itemBuilder: (_) => [
        for (final order in orders.entries)
          PopupMenuItem(value: order.key, child: Text(order.value)),
      ],
      child: ConstrainedBox(
        constraints: AppSpace.tapConstraints.copyWith(
          maxWidth: MediaQuery.sizeOf(context).width * 0.7,
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: AppSpace.md),
          child: Center(
            widthFactor: 1,
            child: Text(
              orders[current] ?? l.findTravelersSortBestMatch,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: Theme.of(
                context,
              ).textTheme.titleSmall?.copyWith(color: context.colors.info),
            ),
          ),
        ),
      ),
    );
  }
}

class _ListFooter extends StatelessWidget {
  const _ListFooter({
    required this.hasMore,
    required this.isLoadingMore,
    required this.error,
    required this.onRetry,
    required this.onShowMore,
  });

  final bool hasMore;
  final bool isLoadingMore;
  final Object? error;
  final VoidCallback onRetry;
  final VoidCallback onShowMore;

  @override
  Widget build(BuildContext context) {
    final l = L.of(context);

    if (isLoadingMore) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: AppSpace.lg),
        child: Center(
          child: SizedBox(
            width: 24,
            height: 24,
            child: CircularProgressIndicator(strokeWidth: 2.5),
          ),
        ),
      );
    }

    if (error != null) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: AppSpace.md),
        child: Center(
          child: AppButton(
            label: l.actionRetry,
            variant: AppButtonVariant.secondary,
            expand: false,
            onPressed: onRetry,
          ),
        ),
      );
    }

    if (hasMore) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: AppSpace.sm),
        child: Center(
          child: AppButton(
            label: l.findTravelersShowMore,
            variant: AppButtonVariant.tertiary,
            expand: false,
            onPressed: onShowMore,
          ),
        ),
      );
    }

    return const SizedBox(height: AppSpace.lg);
  }
}

// ---------------------------------------------------------------------------
// Candidate Detail / "View Trip" Sheet
// ---------------------------------------------------------------------------

/// What the trip sheet was asked to do; null when the sender just closed it.
enum _TripSheetResult { propose, updateParcel, viewOffer }

class _TripDetailPage extends StatelessWidget {
  const _TripDetailPage({
    required this.candidate,
    required this.requestSummary,
    required this.requestId,
    this.onBlocked,
  });

  final TravelerCandidate candidate;
  final DiscoveryRequestSummary? requestSummary;

  /// The sender's own open request: it lets the server answer this trip's
  /// reviews even when public listings are off.
  final int requestId;

  /// Re-reads the list behind this page once its traveler is blocked.
  final VoidCallback? onBlocked;

  @override
  Widget build(BuildContext context) {
    final l = L.of(context);
    final c = context.colors;
    final text = Theme.of(context).textTheme;
    final locale = Localizations.localeOf(context);

    final traveler = candidate.traveler;
    final name = traveler.displayName.trim();
    final canPropose = candidate.can(CandidateAction.proposeOffer);
    final parcelUpdate = candidate.parcelUpdate;
    final canUpdate =
        candidate.can(CandidateAction.updateParcel) &&
        parcelUpdate != null &&
        parcelUpdate.isNotEmpty;
    final negotiation = candidate.negotiation;
    final viewMatchId = candidate.can(CandidateAction.viewOffer)
        ? negotiation?.matchId
        : null;
    final declinedForGood = negotiation?.isClosed ?? false;
    final partialLines = partialMatchLines(
      l,
      differences: candidate.differences,
      routeDifference: candidate.routeDifference,
    );
    final partialNotice = partialLines.isEmpty
        ? null
        : partialLeadNotice(l, candidate, requestSummary);
    final route = candidate.route;
    final multiLeg =
        route.segments.length > 1 ||
        route.continuesBefore ||
        route.continuesAfter;
    final parcelPart =
        route.stops.length > 1 &&
            (route.continuesBefore ||
                route.continuesAfter ||
                partialLines.isNotEmpty)
        ? (first: 0, last: route.stops.length - 1)
        : null;
    final pickupLabel = placeLabel(requestSummary?.pickupPlace);
    final deliveryLabel = placeLabel(requestSummary?.deliveryPlace);
    final firstStop = route.stops.firstOrNull;
    final lastStop = route.stops.lastOrNull;
    final departsAt =
        candidate.departsAt ?? route.segments.firstOrNull?.departAt;
    final arrivesAt =
        candidate.arrivesAt ?? route.segments.lastOrNull?.arriveAt;
    final zones = {
      for (final stop in route.stops)
        if (stop.timeZone != null && stop.timeZone!.isNotEmpty) stop.timeZone!,
    };
    final showsLocalTimes =
        zones.length > 1 ||
        (firstStop != null &&
            departsAt != null &&
            PlaceClock.differsFromDevice(firstStop.timeZone, departsAt)) ||
        (lastStop != null &&
            arrivesAt != null &&
            PlaceClock.differsFromDevice(lastStop.timeZone, arrivesAt));

    TripEnd stopEnd(RouteStopNode stop, DateTime? at) => TripEnd(
      place: stop.label,
      countryCode: stop.countryCode,
      time: at == null
          ? null
          : LocaleFormats.time(locale, at, zone: stop.timeZone),
      note: at == null
          ? null
          : LocaleFormats.dayMonth(locale, at, zone: stop.timeZone),
    );

    final fitRows = _fitRows(context, candidate, requestSummary);
    final checkRows = _checkRows(context, candidate);
    final hasVolumeCaveat = candidate.caveats.contains('volume_unverified');

    final footer = canPropose
        ? AppButton(
            label: l.offerProposeTitle,
            onPressed: () =>
                Navigator.of(context).pop(_TripSheetResult.propose),
          )
        : viewMatchId != null
        ? AppButton(
            label: l.discoveryViewOffer,
            onPressed: () =>
                Navigator.of(context).pop(_TripSheetResult.viewOffer),
          )
        : declinedForGood
        ? InfoNotice(
            message: l.discoveryDeclinedChooseAnother,
            tone: StatusTone.neutral,
            icon: Icons.do_not_disturb_on_rounded,
          )
        : canUpdate
        ? Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              AppButton(
                label: updateParcelButtonLabel(l, candidate),
                onPressed: () =>
                    Navigator.of(context).pop(_TripSheetResult.updateParcel),
              ),
              if (name.isNotEmpty) ...[
                const SizedBox(height: AppSpace.sm),
                Text(
                  l.findTravelersUpdateCaption(name),
                  textAlign: TextAlign.center,
                  style: text.bodySmall?.copyWith(color: c.textSecondary),
                ),
              ],
            ],
          )
        : AppButton(label: l.offerProposeTitle, onPressed: null);

    return AppScaffold(
      topBar: AppTopBar(
        title: l.tripDetailsTitle,
        showTitle: false,
        showBack: true,
        actions: [
          ListingSafetyMenu(
            target: ListingTarget.trip(candidate.journeyId),
            name: traveler.displayName,
            onBlocked: onBlocked,
          ),
        ],
      ),
      footer: footer,
      body: ListView(
        padding: AppScrollPadding.pageWithFooter(context, top: AppSpace.xs),
        children: [
          Row(
            children: [
              AppAvatar(
                initials: travelerInitial(name),
                name: name,
                photo: traveler.photo,
                size: 56,
                isVerified: traveler.identityVerified,
              ),
              const SizedBox(width: AppSpace.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (name.isNotEmpty)
                      Semantics(
                        header: true,
                        child: Text(name, style: text.headlineMedium),
                      ),
                    Wrap(
                      crossAxisAlignment: WrapCrossAlignment.center,
                      spacing: AppSpace.xs,
                      children: [
                        if (traveler.rating.hasScore) ...[
                          Icon(
                            Icons.star_rounded,
                            size: AppIconSize.medium,
                            color: c.star,
                          ),
                          Text(
                            formatRating(context, traveler.rating.average!),
                            style: text.titleSmall,
                          ),
                        ] else
                          Text(
                            l.findTravelersNewTraveller,
                            style: text.bodyMedium?.copyWith(
                              color: c.textSecondary,
                            ),
                          ),
                        if (traveler.completedDeliveries > 0) ...[
                          Text(
                            '·',
                            style: text.bodyMedium?.copyWith(
                              color: c.textSecondary,
                            ),
                          ),
                          Text(
                            l.findTravelersDeliveries(
                              traveler.completedDeliveries,
                            ),
                            style: text.bodyMedium?.copyWith(
                              color: c.textSecondary,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: AppSpace.lg),
          if (firstStop != null && lastStop != null) ...[
            AppCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (partialLines.length > 1 &&
                      pickupLabel != null &&
                      deliveryLabel != null) ...[
                    Row(
                      children: [
                        Text(
                          l.tripYourParcel,
                          style: text.labelMedium?.copyWith(
                            color: c.textSecondary,
                          ),
                        ),
                        const SizedBox(width: AppSpace.sm),
                        Expanded(
                          child: InlineRoute(
                            stops: [
                              InlineRouteStop(label: pickupLabel),
                              InlineRouteStop(label: deliveryLabel),
                            ],
                            style: text.labelMedium?.copyWith(
                              color: c.textPrimary,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: AppSpace.md),
                  ],
                  TripTimes(
                    mode: candidate.primaryMode,
                    from: stopEnd(firstStop, departsAt),
                    to: stopEnd(lastStop, arrivesAt),
                  ),
                  if (showsLocalTimes && !multiLeg) ...[
                    const SizedBox(height: AppSpace.sm),
                    HintLine(
                      text: l.itineraryLocalTimes,
                      icon: Icons.schedule_rounded,
                    ),
                  ],
                  if (partialNotice != null) ...[
                    const SizedBox(height: AppSpace.md),
                    InfoNotice(
                      title: partialNotice.title,
                      message: partialNotice.message,
                      tone: StatusTone.action,
                      icon: Icons.alt_route_rounded,
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(height: AppSpace.md),
          ] else if (partialNotice != null) ...[
            InfoNotice(
              title: partialNotice.title,
              message: partialNotice.message,
              tone: StatusTone.action,
              icon: Icons.alt_route_rounded,
            ),
            const SizedBox(height: AppSpace.md),
          ],
          if (multiLeg) ...[
            AppCard(
              child: ItineraryTimeline(
                stops: [
                  for (final stop in route.stops)
                    ItineraryStop(
                      label: stop.label,
                      countryCode: stop.countryCode,
                      airportIata: stop.airportIata,
                      timeZone: stop.timeZone,
                    ),
                ],
                legs: [
                  for (final leg in route.segments)
                    ItineraryLeg(
                      mode: leg.mode,
                      departAt: leg.departAt,
                      arriveAt: leg.arriveAt,
                    ),
                ],
                continuesBefore: route.continuesBefore,
                continuesAfter: route.continuesAfter,
                parcelPart: parcelPart,
              ),
            ),
            const SizedBox(height: AppSpace.md),
          ],
          AppRowCard(
            children: [
              ...fitRows,
              ...checkRows,
              if (hasVolumeCaveat)
                AppRow(
                  leading: Icon(
                    Icons.straighten_rounded,
                    size: AppIconSize.large,
                    color: c.waiting,
                  ),
                  title: l.findTravelersCaveatVolume,
                ),
              AppRow(
                icon: Icons.star_outline_rounded,
                title: l.tripWhatPeopleSay,
                subtitle: traveler.rating.hasScore
                    ? l.reviewsCount(traveler.rating.count)
                    : l.findTravelersNewTraveller,
                onTap: () => context.openTripReviews(
                  candidate.journeyId,
                  requestId: requestId,
                ),
              ),
            ],
          ),
          // Saying "refresh and try again" would contradict the action that is
          // the real answer: propose, view an open offer, update the parcel, or
          // a closed decline.
          if (!canPropose &&
              !canUpdate &&
              !declinedForGood &&
              viewMatchId == null) ...[
            const SizedBox(height: AppSpace.md),
            InfoNotice(
              message: l.discoveryProposeBlocked,
              tone: StatusTone.waiting,
              icon: Icons.info_outline_rounded,
            ),
          ],
        ],
      ),
    );
  }
}

/// Confirms the sender's own parcel change before it is sent.
///
/// Answers `true` once the server accepted it; the caller closes the loop by
/// re-reading the list. The map sent is the candidate's `parcel_update`
/// unchanged — the server re-validates every field.
class _UpdateParcelSheet extends ConsumerStatefulWidget {
  const _UpdateParcelSheet({
    required this.candidate,
    required this.requestSummary,
    required this.requestId,
  });

  final TravelerCandidate candidate;
  final DiscoveryRequestSummary? requestSummary;
  final int requestId;

  @override
  ConsumerState<_UpdateParcelSheet> createState() => _UpdateParcelSheetState();
}

class _UpdateParcelSheetState extends ConsumerState<_UpdateParcelSheet> {
  bool _busy = false;
  String? _notice;

  Map<String, dynamic> get _changes =>
      widget.candidate.parcelUpdate ?? const <String, dynamic>{};

  Future<void> _confirm() async {
    if (_busy) return;
    final l = L.of(context);
    setState(() {
      _busy = true;
      _notice = null;
    });

    try {
      await ref
          .read(requestRepositoryProvider)
          .update(widget.requestId, _changes);
      if (mounted) Navigator.of(context).pop(true);
    } on ApiException catch (error) {
      if (!mounted) return;
      if (isEmailVerificationRequired(error)) {
        await handleEmailVerificationRequired(context, error);
        return;
      }
      // `route_country_changed` and `route_too_far` are 400 too: the suggestion
      // is out of date.
      final stale = error.statusCode == 400;
      setState(() {
        _notice = switch (error.code) {
          ApiErrorCode.parcelHasDeal ||
          ApiErrorCode.parcelNotUpdatable => l.updateParcelNotAllowed,
          _ =>
            stale ? l.updateParcelStale : describeFailure(context, error).body,
        };
      });
      // The list is showing a world the server has moved past; re-read it
      // behind the notice so the sender's next look is right.
      if (stale) {
        ref.read(findTravelersControllerProvider(widget.requestId)).refresh();
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = L.of(context);
    final locale = Localizations.localeOf(context);
    final summary = widget.requestSummary;
    final changes = _changes;
    final routeDifference = widget.candidate.routeDifference;
    final pickup = routeDifference?.pickup;
    final delivery = routeDifference?.delivery;

    // A key not sent keeps the parcel's current value, so the new side is the
    // changed value merged over the old one.
    final oldWindow = _rangeText(
      locale,
      summary?.readyWindowStart,
      summary?.readyWindowEnd,
      zone: summary?.pickupPlace?.timeZone,
    );
    final newWindow = _rangeText(
      locale,
      _dateOf(changes['ready_window_start']) ?? summary?.readyWindowStart,
      _dateOf(changes['ready_window_end']) ?? summary?.readyWindowEnd,
      zone: pickup?.place.timeZone ?? summary?.pickupPlace?.timeZone,
    );
    final oldDeadline = summary?.deadlineAt;
    final newDeadline = _dateOf(changes['deadline_at']) ?? oldDeadline;
    final oldDeadlineZone = summary?.deliveryPlace?.timeZone;
    final newDeadlineZone =
        delivery?.place.timeZone ?? summary?.deliveryPlace?.timeZone;

    final rows = <Widget>[
      if (changes.containsKey('pickup_place_id') && pickup != null)
        DetailRow(
          label: l.requestPickupLocation,
          value: _Change(
            from: placeLabel(summary?.pickupPlace),
            to: placeLabel(pickup.place),
          ),
        ),
      if (changes.containsKey('delivery_place_id') && delivery != null)
        DetailRow(
          label: l.requestDeliveryLocation,
          value: _Change(
            from: placeLabel(summary?.deliveryPlace),
            to: placeLabel(delivery.place),
          ),
        ),
      if ((changes.containsKey('ready_window_start') ||
              changes.containsKey('ready_window_end')) &&
          newWindow != null)
        DetailRow(
          label: l.requestReadyWindow,
          value: _Change(from: oldWindow, to: newWindow),
        ),
      if (changes.containsKey('deadline_at') && newDeadline != null)
        DetailRow(
          label: l.requestDeadline,
          value: _Change(
            from: oldDeadline == null
                ? null
                : LocaleFormats.dateTime(
                    locale,
                    oldDeadline,
                    zone: oldDeadlineZone,
                  ),
            to: LocaleFormats.dateTime(
              locale,
              newDeadline,
              zone: newDeadlineZone,
            ),
          ),
        ),
    ];

    final pickupChanged = changes.containsKey('pickup_place_id');
    final deliveryChanged = changes.containsKey('delivery_place_id');
    final pickupCity = pickupChanged
        ? placeLabel(pickup?.place) ?? placeLabel(summary?.pickupPlace)
        : placeLabel(summary?.pickupPlace);
    final deliveryCity = deliveryChanged
        ? placeLabel(delivery?.place) ?? placeLabel(summary?.deliveryPlace)
        : placeLabel(summary?.deliveryPlace);
    final handOver =
        (pickupChanged || deliveryChanged) &&
            pickupCity != null &&
            deliveryCity != null
        ? l.updateParcelHandOver(pickupCity, deliveryCity)
        : null;

    return AppSheet(
      title: l.updateParcelTitle,
      footer: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          AppButton(
            label: l.updateParcelConfirm,
            isLoading: _busy,
            onPressed: _confirm,
          ),
          const SizedBox(height: AppSpace.xs),
          AppButton(
            label: l.actionCancel,
            variant: AppButtonVariant.secondary,
            onPressed: _busy ? null : () => Navigator.of(context).pop(),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (_notice != null) ...[
            InfoNotice(
              message: _notice!,
              tone: StatusTone.waiting,
              icon: Icons.sync_problem_rounded,
            ),
            const SizedBox(height: AppSpace.md),
          ],
          ...rows,
          const SizedBox(height: AppSpace.md),
          InfoNotice(
            message: [
              l.updateParcelPriceStays,
              ?handOver,
              l.updateParcelOffersNote,
            ].join('\n'),
            tone: StatusTone.waiting,
            icon: Icons.info_outline_rounded,
          ),
        ],
      ),
    );
  }
}

DateTime? _dateOf(Object? raw) {
  final text = raw is String && raw.isNotEmpty ? raw : null;
  return text == null ? null : DateTime.tryParse(text)?.toLocal();
}

/// A window rendered as one range on the pickup city's clock, or as the single
/// date it has.
String? _rangeText(
  Locale locale,
  DateTime? start,
  DateTime? end, {
  String? zone,
}) => switch ((start, end)) {
  (final DateTime from, final DateTime to) => LocaleFormats.range(
    locale,
    from,
    to,
    zone: zone,
  ),
  (final DateTime only, null) || (null, final DateTime only) =>
    LocaleFormats.dateTime(locale, only, zone: zone),
  _ => null,
};

/// A before → after value. The arrow is the route glyph, mirrored by the text
/// direction, so Arabic reads the sequence right to left like every route.
class _Change extends StatelessWidget {
  const _Change({required this.from, required this.to});

  final String? from;
  final String? to;

  @override
  Widget build(BuildContext context) {
    final style = Theme.of(
      context,
    ).textTheme.bodyMedium?.copyWith(color: context.colors.textPrimary);
    final previous = from ?? '';
    final next = to ?? '';
    if (previous.isEmpty || next.isEmpty) {
      return Text(
        next.isNotEmpty ? next : previous,
        style: style,
        textAlign: TextAlign.end,
      );
    }
    return InlineRoute(
      stops: [
        InlineRouteStop(label: previous),
        InlineRouteStop(label: next),
      ],
      style: style,
    );
  }
}

List<Widget> _fitRows(
  BuildContext context,
  TravelerCandidate candidate,
  DiscoveryRequestSummary? requestSummary,
) {
  final l = L.of(context);
  final c = context.colors;
  final locale = Localizations.localeOf(context);
  final seen = <String>{};
  final rows = <Widget>[];

  void addRow(String title) {
    if (!seen.add(title)) return;
    rows.add(
      AppRow(
        leading: Icon(
          Icons.check_circle_outline_rounded,
          size: AppIconSize.large,
          color: c.success,
        ),
        title: title,
      ),
    );
  }

  final routeFit = switch (candidate.routeFit) {
    RouteFit.excellent => l.findTravelersRouteFitExcellent,
    RouteFit.good => l.findTravelersRouteFitGood,
    RouteFit.compatible => l.findTravelersRouteFitCompatible,
    RouteFit.unknown => null,
  };
  if (routeFit != null) addRow(routeFit);

  for (final reason in candidate.matchReasons) {
    final rendered = switch (reason.code) {
      'picks_up_in' =>
        reason.place != null
            ? placeSentence(l.findTravelersPicksUpIn(reason.place!))
            : null,
      'arrives_in' =>
        reason.place != null
            ? placeSentence(l.findTravelersArrivesIn(reason.place!))
            : null,
      'direct_leg' => l.findTravelersDirectLeg,
      'transfers' =>
        reason.count != null ? l.findTravelersTransfers(reason.count!) : null,
      'whole_trip_matches' => l.findTravelersWholeTripMatches,
      'arrives_before_deadline' =>
        reason.arrivesAt != null && reason.deadlineAt != null
            ? l.findTravelersArrivesBeforeDeadline(
                LocaleFormats.dateTime(
                  locale,
                  reason.arrivesAt!,
                  zone: requestSummary?.deliveryPlace?.timeZone,
                ),
                LocaleFormats.dateTime(
                  locale,
                  reason.deadlineAt!,
                  zone: requestSummary?.deliveryPlace?.timeZone,
                ),
              )
            : null,
      'has_room_for' =>
        reason.weightKg != null
            ? l.findTravelersHasRoomFor(reason.weightKg!)
            : null,
      _ => null,
    };
    if (rendered != null) addRow(rendered);
  }

  if (candidate.timingFit != null) {
    final timingText = switch (candidate.timingFit!) {
      TimingFit.comfortable => l.findTravelersTimingComfortable,
      TimingFit.fits => l.findTravelersTimingFits,
      TimingFit.unknown => null,
    };
    if (timingText != null) addRow(timingText);
  }

  return rows;
}

/// What Wassla checked, kept apart from why the route fits.
List<Widget> _checkRows(BuildContext context, TravelerCandidate candidate) {
  final l = L.of(context);
  final c = context.colors;
  final items = {
    for (final reason in candidate.matchReasons)
      if (reason.code == 'identity_verified')
        l.findTravelersIdentityVerified
      else if (reason.code == 'flight_proof_approved')
        l.findTravelersFlightProofApproved
      else if (reason.code == 'sea_proof_approved')
        l.findTravelersSeaProofApproved,
  };
  return [
    for (final item in items)
      AppRow(
        leading: Icon(
          Icons.verified_user_outlined,
          size: AppIconSize.large,
          color: c.success,
        ),
        title: item,
        subtitle: l.findTravelersTrustTitle,
      ),
  ];
}

// ---------------------------------------------------------------------------
// Propose Sheet with Additive Boost
// ---------------------------------------------------------------------------

@immutable
class _ProposeOutcome {
  const _ProposeOutcome.sent(this.matchId, this.expiresAt)
    : staleCode = null,
      alreadyPending = false;
  const _ProposeOutcome.pending(this.matchId)
    : expiresAt = null,
      staleCode = null,
      alreadyPending = true;
  const _ProposeOutcome.stale(this.staleCode)
    : matchId = null,
      expiresAt = null,
      alreadyPending = false;

  final int? matchId;

  /// When the traveler's answer is due, as the server stated it.
  final DateTime? expiresAt;
  final ApiErrorCode? staleCode;

  /// True when no offer was sent because one was already waiting: the outcome
  /// opens that negotiation instead of announcing a new offer.
  final bool alreadyPending;
}

class _ProposeSheet extends ConsumerStatefulWidget {
  const _ProposeSheet({required this.candidate, required this.requestId});

  final TravelerCandidate candidate;

  /// The parcel this screen is browsing for.
  final int requestId;

  @override
  ConsumerState<_ProposeSheet> createState() => _ProposeSheetState();
}

class _ProposeSheetState extends ConsumerState<_ProposeSheet> {
  bool _busy = false;
  String? _notice;

  Future<void> _send() async {
    if (_busy) return;
    final l = L.of(context);
    final target = widget.candidate.proposal;
    if (target == null) {
      setState(() => _notice = l.discoveryProposeBlocked);
      return;
    }

    setState(() {
      _busy = true;
      _notice = null;
    });

    try {
      final offer = await ref
          .read(matchingRepositoryProvider)
          .propose(
            parcelId: widget.requestId,
            journeyId: target.journeyId,
            startLegId: target.startLegId,
            endLegId: target.endLegId,
          );
      if (!mounted) return;
      refreshVolatileState(ref);
      Navigator.of(
        context,
      ).pop(_ProposeOutcome.sent(offer.matchId, offer.expiresAt));
    } on ApiException catch (error) {
      if (!mounted) return;
      _handle(error);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _handle(ApiException error) {
    final l = L.of(context);

    // The traveler cannot be paid in the currency the sender paid in. Not a
    // generic failure: the sender should choose another traveler.
    if (error.code == ApiErrorCode.paymentCurrencyNotAccepted) {
      setState(() => _notice = l.offerPaymentCurrencySender);
      return;
    }

    // A request was already waiting with this traveler: nothing was sent, and
    // the server names the request to open instead.
    if (error.code == ApiErrorCode.offerAlreadyPending) {
      final matchId = error.intExtra('match_id');
      if (matchId != null) {
        Navigator.of(context).pop(_ProposeOutcome.pending(matchId));
        return;
      }
    }

    // The traveler closed this trip to this parcel. It is not an error to
    // report: the refreshed row says "Declined" plainly.
    if (error.code == ApiErrorCode.travelerDeclined) {
      AppSnack.info(context, l.discoveryDeclinedChooseAnother);
      Navigator.of(context).pop(_ProposeOutcome.stale(error.code));
      return;
    }

    // Known authoritative conflict/stale causes
    final closing = switch (error.code) {
      ApiErrorCode.capacityExceeded => l.staleCapacityExceeded,
      ApiErrorCode.requestNotOpen => l.staleRequestNotOpen,
      ApiErrorCode.requestAlreadyMatched => l.staleRequestAlreadyMatched,
      ApiErrorCode.journeyNotActive => l.staleJourneyNotActive,
      ApiErrorCode.invalidLegRange => l.discoveryLegRangeMoved,
      ApiErrorCode.incompatibleCandidate => l.discoveryIncompatibleCount(
        error.stringListExtra('rejection_codes').length,
      ),
      _ => null,
    };

    if (closing != null) {
      AppSnack.info(context, closing);
      Navigator.of(context).pop(_ProposeOutcome.stale(error.code));
      return;
    }

    // Safe fallback for unmapped 409 conflict or stale response
    if (error.statusCode == 409 || error.code.impliesStaleClientState) {
      AppSnack.info(context, staleMessage(context, error.code));
      Navigator.of(context).pop(_ProposeOutcome.stale(error.code));
      return;
    }

    AppSnack.failure(context, error);
  }

  @override
  Widget build(BuildContext context) {
    final l = L.of(context);
    final traveler = widget.candidate.traveler;
    final canPropose = widget.candidate.proposal != null;
    final name = traveler.displayName;

    return AppSheet(
      title: l.offerProposeTitle,
      subtitle: name.isNotEmpty ? name : null,
      footer: AppButton(
        label: name.isEmpty
            ? l.offerProposeTitle
            : personSentence(l.discoveryAskToCarry(name)),
        isLoading: _busy,
        onPressed: canPropose ? _send : null,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (_notice != null) ...[
            InfoNotice(
              message: _notice!,
              tone: StatusTone.waiting,
              icon: Icons.sync_problem_rounded,
            ),
            const SizedBox(height: AppSpace.md),
          ],

          // Route Summary
          InlineRoute(
            stops: widget.candidate.route.stops
                .map(
                  (s) => InlineRouteStop(
                    label: s.label,
                    airportIata: s.airportIata,
                  ),
                )
                .toList(),
          ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Screen State Views (No candidates, Ineligible, Loading)
// ---------------------------------------------------------------------------

class _NoCandidatesView extends StatelessWidget {
  const _NoCandidatesView({
    required this.requestId,
    required this.summary,
    required this.header,
    required this.alerts,
    required this.alertsBusy,
    required this.onToggleAlerts,
    required this.onExtendDeadline,
    required this.onRefresh,
  });

  final int requestId;
  final DiscoveryRequestSummary? summary;
  final List<Widget> header;
  final bool? alerts;
  final bool alertsBusy;
  final ValueChanged<bool>? onToggleAlerts;
  final VoidCallback onExtendDeadline;
  final Future<void> Function() onRefresh;

  @override
  Widget build(BuildContext context) {
    final l = L.of(context);
    final locale = Localizations.localeOf(context);
    final summary = this.summary;
    final from = placeLabel(summary?.pickupPlace);
    final to = placeLabel(summary?.deliveryPlace);
    final deadline = summary?.deadlineAt;
    final weight = summary?.actualWeightKg ?? summary?.chargeableWeightKg;
    final deadlineText = deadline == null
        ? null
        : LocaleFormats.dayMonth(
            locale,
            deadline,
            zone: summary?.deliveryPlace?.timeZone,
          );

    // Per J5 instruction: DO NOT show "Boost request" here.
    // Boost does not create compatibility or alter traveler ordering on Find Travelers.
    return RefreshIndicator(
      onRefresh: onRefresh,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: AppScrollPadding.page(context, top: AppSpace.sm),
        children: [
          ...header,
          if (summary != null) ...[
            AppCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (from != null && to != null) ...[
                    LayoutBuilder(
                      builder: (context, constraints) {
                        final sideMax = constraints.maxWidth * 0.4;
                        return Row(
                          children: [
                            ConstrainedBox(
                              constraints: BoxConstraints(maxWidth: sideMax),
                              child: PlaceName(
                                label: from,
                                countryCode: summary.pickupPlace?.countryCode,
                              ),
                            ),
                            const SizedBox(width: AppSpace.sm),
                            const Expanded(
                              child: SizedBox(
                                height: 20,
                                child: JourneyLine(mode: TransportMode.flight),
                              ),
                            ),
                            const SizedBox(width: AppSpace.sm),
                            ConstrainedBox(
                              constraints: BoxConstraints(maxWidth: sideMax),
                              child: PlaceName(
                                label: to,
                                countryCode: summary.deliveryPlace?.countryCode,
                              ),
                            ),
                          ],
                        );
                      },
                    ),
                    const SizedBox(height: AppSpace.md),
                    const Divider(),
                    const SizedBox(height: AppSpace.xs),
                  ],
                  AppRow(
                    leading: ParcelThumb(
                      requestId: requestId,
                      category: summary.category,
                      showKind: false,
                      size: 48,
                    ),
                    title: _parcelTitle(l, summary),
                    subtitle: [
                      if (weight != null) formatWeight(context, weight),
                      if (deadlineText != null)
                        l.findTravelersByDate(deadlineText),
                    ].join(' · '),
                  ),
                ],
              ),
            ),
            const SizedBox(height: AppSpace.md),
          ],
          AppRowCard(
            children: [
              if (alerts != null && onToggleAlerts != null)
                _AlertsSwitchTile(
                  title: l.findTravelersAlertTitle,
                  subtitle: l.findTravelersAlertBody,
                  value: alerts!,
                  busy: alertsBusy,
                  onChanged: onToggleAlerts!,
                ),
              AppRow(
                icon: Icons.event_outlined,
                title: l.findTravelersMoreTimeTitle,
                subtitle: l.findTravelersMoreTimeBody,
                onTap: onExtendDeadline,
              ),
            ],
          ),
          const SizedBox(height: AppSpace.md),
          HintLine(
            icon: Icons.undo_rounded,
            text: deadlineText == null
                ? l.findTravelersRefundHintNoDate
                : l.findTravelersRefundHint(deadlineText),
          ),
        ],
      ),
    );
  }
}

class _IneligibleView extends StatelessWidget {
  const _IneligibleView({
    required this.requestId,
    required this.reason,
    required this.header,
  });

  final List<Widget> header;

  final int requestId;
  final IneligibleReason? reason;

  @override
  Widget build(BuildContext context) {
    final l = L.of(context);

    final (title, body, actionLabel, onAction) = switch (reason) {
      // The button opens the posting payment, so it says so. "Continue" named
      // the flow rather than the thing the sender has to do.
      IneligibleReason.awaitingDeposit => (
        l.postingPaymentTitle,
        l.findTravelersIneligibleAwaitingDeposit,
        l.findTravelersPayDeposit,
        () => context.openPostingPayment(requestId),
      ),
      IneligibleReason.alreadyMatched => (
        l.findTravelersIneligibleAlreadyMatched,
        '',
        l.actionBack,
        () => context.openRequest(requestId),
      ),
      IneligibleReason.closed => (
        l.findTravelersIneligibleClosed,
        '',
        l.actionBack,
        () => context.openRequest(requestId),
      ),
      IneligibleReason.inProgress => (
        l.findTravelersIneligibleInProgress,
        '',
        l.actionBack,
        () => context.openRequest(requestId),
      ),
      // Was `findTravelersIneligibleClosed`, which told the sender their
      // request was closed on the strength of a reason the client could not
      // read. Saying less is the honest answer.
      null || IneligibleReason.unknown => (
        l.findTravelersIneligibleUnknown,
        '',
        l.actionBack,
        () => context.openRequest(requestId),
      ),
    };

    return ListView(
      padding: AppScrollPadding.page(context, top: AppSpace.sm),
      children: [
        ...header,
        AppEmptyState(
          title: title,
          body: body,
          icon: switch (reason) {
            IneligibleReason.awaitingDeposit => Icons.payment_rounded,
            IneligibleReason.alreadyMatched => Icons.handshake_rounded,
            IneligibleReason.inProgress => Icons.local_shipping_rounded,
            _ => Icons.block_rounded,
          },
          actionLabel: actionLabel,
          onAction: onAction,
        ),
      ],
    );
  }
}

class _LoadingSkeleton extends StatelessWidget {
  const _LoadingSkeleton();

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        for (var i = 0; i < 4; i++) ...[
          const AppCard(
            padding: EdgeInsets.all(AppSpace.md),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    SkeletonBox(width: 34, height: 34, radius: AppRadius.rPill),
                    SizedBox(width: AppSpace.sm),
                    SkeletonBox(width: 100, height: 16),
                    Spacer(),
                    SkeletonBox(width: 40, height: 16),
                  ],
                ),
                SizedBox(height: AppSpace.md),
                SkeletonBox(width: 200, height: 16),
                SizedBox(height: AppSpace.md),
                Row(
                  children: [
                    SkeletonBox(width: 120, height: 14),
                    Spacer(),
                    SkeletonBox(width: 80, height: 14),
                  ],
                ),
                SizedBox(height: AppSpace.sm),
                Row(
                  children: [
                    SkeletonBox(width: 70, height: 12),
                    Spacer(),
                    SkeletonBox(width: 60, height: 12),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: AppSpace.md),
        ],
      ],
    );
  }
}
