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

import '../../app/app_state.dart';
import '../../app/router.dart';
import '../../core/api/api_exception.dart';
import '../../core/api/error_codes.dart';
import '../../core/format/locale_formats.dart';
import '../../core/money/money.dart';
import '../../data/repositories.dart';
import '../../design/components/feedback.dart';
import '../../design/components/forms.dart';
import '../../design/components/money.dart';
import '../../design/components/navigation.dart';
import '../../design/components/primitives.dart';
import '../../design/components/route.dart';
import '../../design/components/sheets.dart';
import '../../design/components/status.dart';
import '../../design/layout/app_scaffold.dart';
import '../../design/tokens.dart';
import '../../domain/find_travelers.dart';
import '../../domain/public_discovery.dart' show ListingTarget;
import '../../l10n/app_localizations.dart';
import '../auth/email_gate.dart';
import '../common/listing_safety.dart';
import '../common/partial_match.dart';
import '../common/traveler_candidate_card.dart';
import '../common/trip_details.dart';
import '../discovery/discovery_actions.dart' show rejectionReasons;
import 'checkout_section.dart';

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

  /// The focus has been dealt with: opened, or explained.
  bool _focusDone = false;

  /// Why the focused trip is not in the list, as the server's machine codes.
  /// Null until it has been asked; empty when the server gave none.
  List<String>? _focusMissingCodes;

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
    final controller = ref.watch(findTravelersControllerProvider(requestId));
    _resolveFocus(controller);
    final showPriceSort =
        ref.watch(travelerPricingPolicyProvider).value?.enabled == true;

    return AppScaffold(
      topBar: AppTopBar(title: l.discoveryTravelersTitle, showBack: true),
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

          final body = switch (state.envelopeState) {
            DiscoveryState.noCandidates => _NoCandidatesView(
              requestId: requestId,
              onRefresh: () => controller.refresh(),
            ),
            DiscoveryState.requestIneligible => _IneligibleView(
              requestId: requestId,
              reason: state.ineligibleReason,
            ),
            DiscoveryState.results || DiscoveryState.unknown =>
              state.candidates.isEmpty
                  ? _NoCandidatesView(
                      requestId: requestId,
                      onRefresh: () => controller.refresh(),
                    )
                  : _CandidateListView(
                      state: state,
                      showPriceSort: showPriceSort,
                      onRefresh: () => controller.refresh(),
                      onLoadMore: () => controller.loadMore(),
                      onSortChanged: (sort) => controller.setSort(sort),
                      onCandidateTap: (candidate) =>
                          _openTripDetail(context, ref, candidate, state),
                    ),
          };

          final missing = _focusMissingCodes;
          if (missing == null) return body;
          final reasons = rejectionReasons(l, missing);
          return Column(
            children: [
              Padding(
                padding: EdgeInsets.fromLTRB(
                  AppSpace.gutter,
                  AppSpace.md,
                  AppSpace.gutter,
                  0,
                ),
                child: InfoNotice(
                  title: l.focusTripMissingTitle,
                  message: reasons.isEmpty
                      ? l.focusTripMissingBody
                      : reasons.map((reason) => '• $reason').join('\n'),
                  tone: StatusTone.waiting,
                  icon: Icons.info_outline_rounded,
                ),
              ),
              Expanded(child: body),
            ],
          );
        },
      ),
    );
  }

  Future<void> _openTripDetail(
    BuildContext context,
    WidgetRef ref,
    TravelerCandidate candidate,
    FindTravelersState state,
  ) async {
    // Authoritative check: view_journey action must be available
    if (!candidate.can(CandidateAction.viewJourney)) return;

    // The trip sheet closes before the next sheet opens. It used to stay
    // mounted underneath, so sending an offer and returning from the negotiation
    // screen landed the sender back on a live "Make an offer" button for a
    // Traveler they had just proposed to. It answers which action was pressed,
    // and null when the sender simply dismissed it.
    final result = await showAppSheet<_TripSheetResult>(
      context,
      builder: (sheetContext) => _TripDetailSheet(
        candidate: candidate,
        requestSummary: state.requestSummary,
        requestId: requestId,
        // The blocked traveler disappears from this list; re-read it so the
        // sender is not left with a row the server no longer shows.
        onBlocked: () =>
            ref.read(findTravelersControllerProvider(requestId)).refresh(),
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
      builder: (sheetContext) => _ProposeSheet(
        candidate: candidate,
        requestSummary: requestSummary,
        requestId: requestId,
      ),
    );

    if (outcome == null || !context.mounted) return null;

    if (outcome.staleCode != null) {
      ref.read(findTravelersControllerProvider(requestId)).refresh();
      return outcome;
    }

    final matchId = outcome.matchId;
    if (matchId != null) {
      ref.read(findTravelersControllerProvider(requestId)).refresh();
      // Nothing was sent this time: an older offer already waits there.
      if (outcome.alreadyPending) {
        AppSnack.info(context, L.of(context).discoveryOfferAlreadyPending);
      } else {
        AppSnack.success(context, L.of(context).discoveryProposalSent);
      }
      context.openNegotiation(matchId);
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
    required this.onRefresh,
    required this.onLoadMore,
    required this.onSortChanged,
    required this.onCandidateTap,
    required this.showPriceSort,
  });

  final FindTravelersState state;

  /// Only while travellers may set a price at all; otherwise the sort would
  /// equal best match and be a pill that does nothing.
  final bool showPriceSort;
  final Future<void> Function() onRefresh;
  final VoidCallback onLoadMore;
  final ValueChanged<String> onSortChanged;
  final ValueChanged<TravelerCandidate> onCandidateTap;

  @override
  Widget build(BuildContext context) {
    final l = L.of(context);

    // The server keeps every direct row before every partial row, across
    // pages, so the first partial row is where the section starts and stays.
    final firstPartial = state.candidates.indexWhere((c) => !c.isDirect);
    final showNoDirectNotice =
        (state.page?.page.directTotal ?? 0) == 0 && state.total > 0;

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
          padding: AppScrollPadding.page(context),
          itemCount: state.candidates.length + 2, // header + items + footer
          itemBuilder: (context, index) {
            if (index == 0) {
              return _SortHeader(
                currentSort: state.sort,
                showPriceSort: showPriceSort,
                total: state.total,
                onSortChanged: onSortChanged,
              );
            }

            final candidateIndex = index - 1;
            if (candidateIndex < state.candidates.length) {
              final candidate = state.candidates[candidateIndex];
              return Padding(
                padding: const EdgeInsets.only(bottom: AppSpace.sm),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (candidateIndex == 0 && showNoDirectNotice)
                      Padding(
                        padding: const EdgeInsets.only(bottom: AppSpace.md),
                        child: InfoNotice(
                          message: l.findTravelersNoDirectBody(state.total),
                          tone: StatusTone.progress,
                          icon: Icons.alt_route_rounded,
                        ),
                      ),
                    // With no direct row above it the notice already says
                    // this; the header only separates two sections.
                    if (candidateIndex == firstPartial && firstPartial > 0)
                      const _PartialSectionHeader(),
                    TravelerCandidateCard(
                      candidate: candidate,
                      onTap: candidate.can(CandidateAction.viewJourney)
                          ? () => onCandidateTap(candidate)
                          : null,
                    ),
                  ],
                ),
              );
            }

            // Footer / pagination indicator
            return _ListFooter(
              hasMore: state.hasMore,
              isLoadingMore: state.isLoadingMore,
              error: state.paginationError,
              onRetry: onLoadMore,
              onShowMore: onLoadMore,
            );
          },
        ),
      ),
    );
  }
}

/// Where the direct fits end and the trips that need a parcel change begin.
class _PartialSectionHeader extends StatelessWidget {
  const _PartialSectionHeader();

  @override
  Widget build(BuildContext context) {
    final l = L.of(context);
    final c = context.colors;
    final text = Theme.of(context).textTheme;

    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpace.md),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            l.findTravelersOtherTripsTitle,
            style: text.titleSmall?.copyWith(fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: AppSpace.xs),
          Text(
            l.findTravelersOtherTripsBody,
            style: text.bodySmall?.copyWith(color: c.textSecondary),
          ),
        ],
      ),
    );
  }
}

class _SortHeader extends StatelessWidget {
  const _SortHeader({
    required this.currentSort,
    required this.total,
    required this.onSortChanged,
    required this.showPriceSort,
  });

  final bool showPriceSort;
  final String currentSort;
  final int total;
  final ValueChanged<String> onSortChanged;

  @override
  Widget build(BuildContext context) {
    final l = L.of(context);
    final c = context.colors;
    final text = Theme.of(context).textTheme;

    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpace.md),
      child: Wrap(
        alignment: WrapAlignment.spaceBetween,
        runAlignment: WrapAlignment.center,
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: AppSpace.sm,
        runSpacing: AppSpace.xs,
        children: [
          Text(
            // Was a bare "4" floating over the list with no noun attached.
            l.findTravelersCount(total),
            style: text.labelMedium?.copyWith(
              color: c.textSecondary,
              fontWeight: FontWeight.w600,
            ),
          ),
          Wrap(
            spacing: AppSpace.xs,
            runSpacing: AppSpace.xs,
            children: [
              _SortPill(
                label: l.findTravelersSortBestMatch,
                isSelected: currentSort == 'best_match',
                onTap: () => onSortChanged('best_match'),
              ),
              _SortPill(
                label: l.findTravelersSortSoonest,
                isSelected: currentSort == 'soonest_departure',
                onTap: () => onSortChanged('soonest_departure'),
              ),
              if (showPriceSort || currentSort == 'listed_price')
                _SortPill(
                  label: l.findTravelersSortPrice,
                  isSelected: currentSort == 'listed_price',
                  onTap: () => onSortChanged('listed_price'),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

class _SortPill extends StatelessWidget {
  const _SortPill({
    required this.label,
    required this.isSelected,
    required this.onTap,
  });

  final String label;
  final bool isSelected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final text = Theme.of(context).textTheme;

    return Material(
      color: isSelected ? c.brand : c.surface,
      borderRadius: AppRadius.rPill,
      elevation: isSelected ? 0 : 0.5,
      child: InkWell(
        onTap: onTap,
        borderRadius: AppRadius.rPill,
        child: Container(
          constraints: AppSpace.tapConstraints,
          padding: const EdgeInsets.symmetric(
            horizontal: AppSpace.sm,
            vertical: AppSpace.xs,
          ),
          decoration: BoxDecoration(
            borderRadius: AppRadius.rPill,
            border: Border.all(color: isSelected ? c.brandInk : c.hairline),
          ),
          child: Text(
            label,
            style: text.labelSmall?.copyWith(
              color: isSelected ? c.onBrand : c.textSecondary,
              fontWeight: isSelected ? FontWeight.w700 : FontWeight.w500,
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

class _TripDetailSheet extends StatelessWidget {
  const _TripDetailSheet({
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

  /// Re-reads the list behind the sheet once its traveler is blocked.
  final VoidCallback? onBlocked;

  @override
  Widget build(BuildContext context) {
    final l = L.of(context);
    final c = context.colors;
    final text = Theme.of(context).textTheme;

    final traveler = candidate.traveler;
    final locale = Localizations.localeOf(context);
    final canPropose = candidate.can(CandidateAction.proposeOffer);
    // The server offers the parcel update on partial rows only, and always
    // with the changes that make this trip fit.
    final canUpdate =
        candidate.can(CandidateAction.updateParcel) &&
        candidate.parcelUpdate != null;
    // An open negotiation is viewed on its own screen; a decline that still
    // allows a higher offer keeps today's propose button with the amount to
    // beat in front of it; a closed one gets a notice and no button.
    final negotiation = candidate.negotiation;
    final viewMatchId = candidate.can(CandidateAction.viewOffer)
        ? negotiation?.matchId
        : null;
    final declinedCanOffer = negotiation?.isReopenable ?? false;
    final declinedForGood = negotiation?.isClosed ?? false;
    final partialLines = partialMatchLines(
      l,
      differences: candidate.differences,
      routeDifference: candidate.routeDifference,
    );
    final route = candidate.route;
    // The drawn route is already the parcel's part whenever it is cut short
    // or the parcel itself needs a change: everything shown is aboard.
    final parcelPart =
        route.stops.length > 1 &&
            (route.continuesBefore ||
                route.continuesAfter ||
                partialLines.isNotEmpty)
        ? (first: 0, last: route.stops.length - 1)
        : null;
    final pickupLabel = placeLabel(requestSummary?.pickupPlace);
    final deliveryLabel = placeLabel(requestSummary?.deliveryPlace);

    return AppSheet(
      title: l.tripDetailsTitle,
      actions: [
        ListingSafetyMenu(
          target: ListingTarget.trip(candidate.journeyId),
          name: traveler.displayName,
          onBlocked: onBlocked,
        ),
      ],
      footer: canPropose
          ? Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (declinedCanOffer) ...[
                  InfoNotice(
                    message: l.discoveryDeclinedCanOfferMore(
                      traveler.displayName,
                      negotiation!.amount.format(locale),
                    ),
                    tone: StatusTone.waiting,
                    icon: Icons.info_outline_rounded,
                  ),
                  const SizedBox(height: AppSpace.sm),
                ],
                AppButton(
                  label: l.offerProposeTitle,
                  onPressed: () =>
                      Navigator.of(context).pop(_TripSheetResult.propose),
                ),
              ],
            )
          : viewMatchId != null
          ? AppButton(
              label: negotiation!.state == NegotiationState.counterReceived
                  ? l.discoveryAnswerCounterOffer
                  : l.discoveryViewOffer,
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
          ? AppButton(
              label: updateParcelButtonLabel(l, candidate),
              onPressed: () =>
                  Navigator.of(context).pop(_TripSheetResult.updateParcel),
            )
          : AppButton(label: l.offerProposeTitle, onPressed: null),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          TravelerPanel(
            name: traveler.displayName,
            verified: traveler.identityVerified,
            rating: traveler.rating,
            completedDeliveries: traveler.completedDeliveries,
            onReviews: () => context.openTripReviews(
              candidate.journeyId,
              requestId: requestId,
            ),
            photo: traveler.photo,
          ),

          const SizedBox(height: AppSpace.lg),

          if (partialLines.isNotEmpty &&
              pickupLabel != null &&
              deliveryLabel != null) ...[
            Row(
              children: [
                Text(
                  l.tripYourParcel,
                  style: text.labelMedium?.copyWith(color: c.textSecondary),
                ),
                const SizedBox(width: AppSpace.sm),
                Expanded(
                  child: InlineRoute(
                    stops: [
                      InlineRouteStop(label: pickupLabel),
                      InlineRouteStop(label: deliveryLabel),
                    ],
                    style: text.labelMedium?.copyWith(color: c.textPrimary),
                  ),
                ),
              ],
            ),
            const SizedBox(height: AppSpace.md),
          ],

          ItineraryTimeline(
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
          PartialMatchNotice(lines: partialLines),

          const SizedBox(height: AppSpace.lg),

          // Match Quality & Timing Fit
          Text(
            partialLines.isEmpty
                ? l.findTravelersWhyThisFits
                : l.findTravelersRouteDetails,
            style: text.titleSmall?.copyWith(fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: AppSpace.sm),
          _WhyThisTripFits(
            candidate: candidate,
            requestSummary: requestSummary,
          ),

          _TripChecks(candidate: candidate),
          _TripCaveats(candidate: candidate),

          // Saying "refresh and try again" would contradict the update button
          // below, which is the real answer on a partial row — or the decline
          // notice, which is the answer on a closed one.
          if (!canPropose && !canUpdate && !declinedForGood) ...[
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
              l.updateParcelOffersNote,
              l.updateParcelMoneyNote,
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

class _WhyThisTripFits extends StatelessWidget {
  const _WhyThisTripFits({
    required this.candidate,
    required this.requestSummary,
  });

  final TravelerCandidate candidate;
  final DiscoveryRequestSummary? requestSummary;

  @override
  Widget build(BuildContext context) {
    final l = L.of(context);
    final c = context.colors;
    final text = Theme.of(context).textTheme;
    final locale = Localizations.localeOf(context);

    final reasons = candidate.matchReasons;
    final items = <String>[];

    for (final reason in reasons) {
      final rendered = switch (reason.code) {
        'picks_up_in' =>
          reason.place != null ? l.findTravelersPicksUpIn(reason.place!) : null,
        'arrives_in' =>
          reason.place != null ? l.findTravelersArrivesIn(reason.place!) : null,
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
        // `identity_verified` and `flight_proof_approved` arrive in the same
        // array but are not reasons this route fits this parcel — they are
        // checks ShipTrip ran on the person and the ticket. They render in
        // their own block so the route explanation stays a route explanation.
        _ => null,
      };
      if (rendered != null && !items.contains(rendered)) {
        items.add(rendered);
      }
    }

    // Add timing fit label if not already present
    if (candidate.timingFit != null) {
      final timingText = switch (candidate.timingFit!) {
        TimingFit.comfortable => l.findTravelersTimingComfortable,
        TimingFit.fits => l.findTravelersTimingFits,
        TimingFit.unknown => null,
      };
      if (timingText != null && !items.contains(timingText)) {
        items.add(timingText);
      }
    }

    if (items.isEmpty) {
      return const SizedBox.shrink();
    }

    return Container(
      padding: const EdgeInsets.all(AppSpace.md),
      decoration: BoxDecoration(
        color: c.surface,
        borderRadius: AppRadius.rMd,
        border: Border.all(color: c.hairline),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (final item in items)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: AppSpace.xs),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Padding(
                    padding: const EdgeInsets.only(top: AppSpace.xs),
                    child: Icon(
                      Icons.check_circle_rounded,
                      size: AppIconSize.small,
                      color: c.success,
                    ),
                  ),
                  const SizedBox(width: AppSpace.sm),
                  Expanded(
                    child: Text(
                      item,
                      style: text.bodyMedium?.copyWith(color: c.textSecondary),
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

/// What ShipTrip checked, kept apart from why the route fits.
///
/// `identity_verified` and the ticket checks used to sit in the same
/// ticked list as "Picks up in Paris", which read as though having a verified
/// passport were a reason the route suited the parcel.
class _TripChecks extends StatelessWidget {
  const _TripChecks({required this.candidate});

  final TravelerCandidate candidate;

  @override
  Widget build(BuildContext context) {
    final l = L.of(context);
    final c = context.colors;
    final text = Theme.of(context).textTheme;

    final items = <String>[
      for (final reason in candidate.matchReasons)
        if (reason.code == 'identity_verified')
          l.findTravelersIdentityVerified
        else if (reason.code == 'flight_proof_approved')
          l.findTravelersFlightProofApproved
        else if (reason.code == 'sea_proof_approved')
          l.findTravelersSeaProofApproved,
    ];
    if (items.isEmpty) return const SizedBox.shrink();

    return Padding(
      padding: const EdgeInsets.only(top: AppSpace.lg),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            l.findTravelersTrustTitle,
            style: text.titleSmall?.copyWith(fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: AppSpace.sm),
          for (final item in {...items})
            Padding(
              padding: const EdgeInsets.symmetric(vertical: AppSpace.xs),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Padding(
                    padding: const EdgeInsets.only(top: AppSpace.xs),
                    child: Icon(
                      Icons.verified_user_outlined,
                      size: AppIconSize.small,
                      color: c.success,
                    ),
                  ),
                  const SizedBox(width: AppSpace.sm),
                  Expanded(
                    child: Text(
                      item,
                      style: text.bodyMedium?.copyWith(color: c.textSecondary),
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

/// What the server could not fully check, said plainly.
///
/// The one caveat a sender can act on is `volume_unverified`: the traveller
/// limits volume on a leg and this request has no dimensions, so the fit was
/// not checked. Other caveats are for support and stay unspoken.
class _TripCaveats extends StatelessWidget {
  const _TripCaveats({required this.candidate});

  final TravelerCandidate candidate;

  @override
  Widget build(BuildContext context) {
    if (!candidate.caveats.contains('volume_unverified')) {
      return const SizedBox.shrink();
    }
    return Padding(
      padding: const EdgeInsets.only(top: AppSpace.lg),
      child: InfoNotice(
        message: L.of(context).findTravelersCaveatVolume,
        tone: StatusTone.waiting,
        icon: Icons.straighten_rounded,
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Propose Sheet with Additive Boost
// ---------------------------------------------------------------------------

@immutable
class _ProposeOutcome {
  const _ProposeOutcome.sent(this.matchId)
    : staleCode = null,
      alreadyPending = false;
  const _ProposeOutcome.pending(this.matchId)
    : staleCode = null,
      alreadyPending = true;
  const _ProposeOutcome.stale(this.staleCode)
    : matchId = null,
      alreadyPending = false;

  final int? matchId;
  final ApiErrorCode? staleCode;

  /// True when no offer was sent because one was already waiting: the outcome
  /// opens that negotiation instead of announcing a new offer.
  final bool alreadyPending;
}

class _ProposeSheet extends ConsumerStatefulWidget {
  const _ProposeSheet({
    required this.candidate,
    required this.requestSummary,
    required this.requestId,
  });

  final TravelerCandidate candidate;
  final DiscoveryRequestSummary? requestSummary;

  /// The parcel this screen is browsing for.
  ///
  /// The sheet used to fall back to the candidate's *journey* id when the
  /// envelope carried no request summary, which would have proposed against
  /// whatever parcel happened to share that number.
  final int requestId;

  @override
  ConsumerState<_ProposeSheet> createState() => _ProposeSheetState();
}

class _ProposeSheetState extends ConsumerState<_ProposeSheet> {
  final _reward = TextEditingController();
  bool _busy = false;
  String? _rewardError;
  String? _notice;

  /// Whether the sender chose "Offer a different amount". With a listed price
  /// the sheet opens on it, one tap from sent.
  bool _custom = false;

  @override
  void initState() {
    super.initState();
    // The sender already chose a reward when they posted the request. Opening
    // this sheet on the *recommendation* silently raised their own offer — a
    // sender who picked EUR 30.00 and tapped Send offer sent EUR 35.00 without
    // ever being told. Their own number is the default; "Use suggested" is
    // still one tap away.
    final listed = widget.candidate.economics?.listed;
    final opening =
        listed?.reward ??
        widget.requestSummary?.chosenRewardEurCents ??
        widget.candidate.economics?.recommendedReward ??
        widget.candidate.economics?.minimumReward;
    // After a decline the next offer must be strictly higher: an amount the
    // server would refuse is not a default, so the field opens empty instead.
    final mustBeat = _mustBeat;
    if (opening != null &&
        opening > 0 &&
        (mustBeat == null || opening > mustBeat)) {
      _reward.text = amountFieldText(Money.eurCents(opening));
    }
  }

  @override
  void dispose() {
    _reward.dispose();
    super.dispose();
  }

  /// The declined amount a re-offer has to beat, or null on a fresh row.
  int? get _mustBeat {
    final negotiation = widget.candidate.negotiation;
    return negotiation != null && negotiation.isReopenable
        ? negotiation.amount.minorUnits
        : null;
  }

  /// Whether the traveler's listed price can be sent in one tap: never at or
  /// below the amount they just declined.
  bool get _listedIsOfferable {
    final listed = widget.candidate.economics?.listed;
    final mustBeat = _mustBeat;
    return listed != null && (mustBeat == null || listed.reward > mustBeat);
  }

  /// The listed price while the sheet is on it, otherwise what was typed.
  ListedPrice? get _offeringListed => _custom || !_listedIsOfferable
      ? null
      : widget.candidate.economics?.listed;

  Future<void> _send() async {
    if (_busy) return;
    final l = L.of(context);
    final locale = Localizations.localeOf(context);
    final target = widget.candidate.proposal;
    final cents = _offeringListed?.reward ?? AppAmountField.centsOf(_reward);

    if (target == null) {
      setState(() => _notice = l.discoveryProposeBlocked);
      return;
    }
    if (cents == null || cents <= 0) {
      setState(
        () => _rewardError = cents == null
            ? AppAmountField.hasExcessPrecision(_reward)
                  ? l.validationMoneyPrecision
                  : l.validationNumberInvalid
            : l.validationMustBePositive,
      );
      return;
    }
    // A strictly higher offer is the server's rule and it is checked there;
    // this only saves a round trip and says the reason in the field.
    final mustBeat = _mustBeat;
    if (mustBeat != null && cents <= mustBeat) {
      setState(
        () => _rewardError = l.offerMoreThan(
          Money.eurCents(mustBeat).format(locale),
        ),
      );
      return;
    }

    setState(() {
      _busy = true;
      _rewardError = null;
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
            travelerRewardEurCents: cents,
          );
      if (!mounted) return;
      refreshVolatileState(ref);
      Navigator.of(context).pop(_ProposeOutcome.sent(offer.matchId));
    } on ApiException catch (error) {
      if (!mounted) return;
      _handle(error);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _handle(ApiException error) {
    final l = L.of(context);
    final locale = Localizations.localeOf(context);

    // Floor moved: correct the field directly
    if (error.code == ApiErrorCode.rewardBelowMinimum) {
      final minimum = error.intExtra('minimum_reward_eur_cents');
      setState(() {
        // The listed price is gone from under the sender, so the field it was
        // standing in for takes over and carries the reason.
        _custom = true;
        _rewardError = minimum == null
            ? l.staleRewardBelowMinimum
            : l.offerBelowMinimum(Money.eurCents(minimum).format(locale));
      });
      return;
    }

    // Not high enough for what the traveler declined: keep the sheet open and
    // name the amount to beat, the server's own figure.
    if (error.code == ApiErrorCode.offerNotHigher) {
      final previous = error.intExtra('previous_reward_eur_cents') ?? _mustBeat;
      setState(() {
        _custom = true;
        _rewardError = previous == null
            ? l.staleTryAgain
            : l.offerMoreThan(Money.eurCents(previous).format(locale));
      });
      return;
    }

    // An offer was already waiting with this traveler: nothing was sent, and
    // the server names the negotiation to open instead.
    if (error.code == ApiErrorCode.offerAlreadyPending) {
      final matchId = error.intExtra('match_id');
      if (matchId != null) {
        Navigator.of(context).pop(_ProposeOutcome.pending(matchId));
        return;
      }
    }

    // The traveler closed this trip to this parcel's offers. It is not an
    // error to report: the refreshed row says "Declined" plainly.
    if (error.code == ApiErrorCode.travelerDeclined) {
      AppSnack.info(context, l.discoveryTravelerDeclined);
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
    final c = context.colors;
    final text = Theme.of(context).textTheme;
    final locale = Localizations.localeOf(context);

    final traveler = widget.candidate.traveler;
    final economics = widget.candidate.economics;
    final request = widget.requestSummary;
    final canPropose = widget.candidate.proposal != null;

    final hasBoost = request != null && request.boostEurCents > 0;
    // The Boost box states the server's own total for the request's chosen
    // reward. It is shown only while the field still holds that reward: a
    // different base would make its "Traveler receives" a number this offer
    // will not carry, and adding the two here is not the client's to do. The
    // submitted offer then publishes its own server total (J6.1).
    final showsRequestTotal =
        hasBoost &&
        AppAmountField.centsOf(_reward) == request.chosenRewardEurCents;
    final minimumReward = economics?.minimumReward != null
        ? Money.eurCents(economics!.minimumReward!)
        : null;
    final recommendedReward = economics?.recommendedReward != null
        ? Money.eurCents(economics!.recommendedReward!)
        : null;
    final listed = economics?.listed;
    final offeringListed = _offeringListed;
    final enteredCents = AppAmountField.centsOf(_reward);
    final mustBeat = _mustBeat;
    final mustBeatLabel = mustBeat == null
        ? null
        : l.offerMoreThan(Money.eurCents(mustBeat).format(locale));
    // The primary action states the price it will send, whether that is the
    // traveller's listed price or one the sender typed. An empty or unusable
    // field falls back to the plain action; tapping it says why.
    final offerCents = offeringListed?.reward ?? enteredCents;

    return AppSheet(
      title: l.offerProposeTitle,
      subtitle: traveler.displayName.isNotEmpty ? traveler.displayName : null,
      footer: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          AppButton(
            label: offerCents == null || offerCents <= 0
                ? l.offerSend
                : l.offerSendListed(Money.eurCents(offerCents).format(locale)),
            isLoading: _busy,
            onPressed: canPropose ? _send : null,
          ),
          if (offeringListed != null) ...[
            const SizedBox(height: AppSpace.xs),
            // Pinned beside the primary action, not scrolled out of sight:
            // it is the one other way to make this offer.
            AppButton(
              label: l.offerDifferentAmount,
              variant: AppButtonVariant.tertiary,
              onPressed: _busy ? null : () => setState(() => _custom = true),
            ),
          ],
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

          const SizedBox(height: AppSpace.lg),

          if (offeringListed != null) ...[
            // The traveller's own price for this parcel, where the offer
            // starts. One tap sends it; the other way in is below.
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(AppSpace.md),
              decoration: BoxDecoration(
                color: c.brandSoft,
                borderRadius: AppRadius.rMd,
                border: Border.all(color: c.brand.withValues(alpha: 0.2)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    l.offerListedLabel,
                    style: text.bodySmall?.copyWith(color: c.textSecondary),
                  ),
                  const SizedBox(height: AppSpace.xs),
                  Text(
                    Money.eurCents(offeringListed.reward).format(locale),
                    style: text.headlineSmall?.copyWith(
                      fontWeight: FontWeight.w700,
                      color: c.brandStrong,
                    ),
                  ),
                ],
              ),
            ),
            if (hasBoost) ...[
              const SizedBox(height: AppSpace.sm),
              Text(
                l.offerBoostAddedOnTop(
                  Money.eurCents(request.boostEurCents).format(locale),
                ),
                style: text.bodySmall?.copyWith(color: c.textSecondary),
              ),
            ],
            const SizedBox(height: AppSpace.md),
            _EconomicsBreakdown(
              economics: economics,
              entered: offeringListed.reward,
              hasBoost: hasBoost,
            ),
          ] else ...[
            // Additive Boost Breakdown (when boost is present)
            if (showsRequestTotal) ...[
              Container(
                padding: const EdgeInsets.all(AppSpace.md),
                decoration: BoxDecoration(
                  color: c.brandSoft,
                  borderRadius: AppRadius.rMd,
                  border: Border.all(color: c.brand.withValues(alpha: 0.2)),
                ),
                child: Column(
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          l.moneyBaseReward,
                          style: text.bodySmall?.copyWith(
                            color: c.textSecondary,
                          ),
                        ),
                        Text(
                          Money.eurCents(
                            request.chosenRewardEurCents,
                          ).format(locale),
                          style: text.bodySmall?.copyWith(
                            fontWeight: FontWeight.w600,
                            color: c.textPrimary,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: AppSpace.xs),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          l.boostTitle,
                          style: text.bodySmall?.copyWith(color: c.brandStrong),
                        ),
                        Text(
                          '+${Money.eurCents(request.boostEurCents).format(locale)}',
                          style: text.bodySmall?.copyWith(
                            fontWeight: FontWeight.w700,
                            color: c.brandStrong,
                          ),
                        ),
                      ],
                    ),
                    const Divider(height: 16),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          l.moneyTravelerReceives,
                          style: text.bodyMedium?.copyWith(
                            fontWeight: FontWeight.w700,
                            color: c.textPrimary,
                          ),
                        ),
                        Text(
                          Money.eurCents(
                            request.totalOfferedRewardEurCents,
                          ).format(locale),
                          style: text.titleSmall?.copyWith(
                            fontWeight: FontWeight.w700,
                            color: c.brandStrong,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(height: AppSpace.lg),
            ],

            // Amount Field
            AppAmountField(
              label: l.offerBaseRewardLabel,
              controller: _reward,
              helper:
                  mustBeatLabel ??
                  (minimumReward == null
                      ? null
                      : l.offerBelowMinimum(minimumReward.format(locale))),
              errorText: _rewardError,
              enabled: !_busy,
              onChanged: (_) => setState(() {}),
            ),

            if (hasBoost) ...[
              const SizedBox(height: AppSpace.xs),
              Text(
                l.offerBoostAddedOnTop(
                  Money.eurCents(request.boostEurCents).format(locale),
                ),
                style: text.bodySmall?.copyWith(color: c.textSecondary),
              ),
            ],

            if (listed != null &&
                enteredCents != null &&
                enteredCents < listed.reward) ...[
              const SizedBox(height: AppSpace.xs),
              Text(
                l.offerBelowListedNote,
                style: text.bodySmall?.copyWith(color: c.textSecondary),
              ),
            ],

            if (recommendedReward != null &&
                (mustBeat == null ||
                    recommendedReward.minorUnits > mustBeat)) ...[
              const SizedBox(height: AppSpace.xs),
              AppButton(
                label: l.offerUseRecommended,
                variant: AppButtonVariant.tertiary,
                expand: false,
                onPressed: () => setState(
                  () => _reward.text = amountFieldText(recommendedReward),
                ),
              ),
            ],

            if (_listedIsOfferable) ...[
              const SizedBox(height: AppSpace.xs),
              AppButton(
                label: l.offerUseListed,
                variant: AppButtonVariant.tertiary,
                expand: false,
                onPressed: _busy
                    ? null
                    : () => setState(() {
                        _custom = false;
                        _rewardError = null;
                      }),
              ),
            ],

            const SizedBox(height: AppSpace.md),

            // Authoritative Economics Breakdown
            _EconomicsBreakdown(
              economics: economics,
              entered: enteredCents,
              hasBoost: hasBoost,
            ),
          ],
        ],
      ),
    );
  }
}

class _EconomicsBreakdown extends StatelessWidget {
  const _EconomicsBreakdown({
    required this.economics,
    required this.entered,
    this.hasBoost = false,
  });

  final CandidateEconomics? economics;
  final int? entered;

  /// These blocks price the base reward only. With a Boost on the request,
  /// "Traveler receives" and "You pay" would each understate the real figure,
  /// so the lines are named as base amounts instead.
  final bool hasBoost;

  @override
  Widget build(BuildContext context) {
    final l = L.of(context);
    final econ = economics;
    if (econ == null) return const SizedBox.shrink();

    // Consume authoritative server economics block. The listed price's own
    // block when that is what was typed or chosen, never a guess at a fee.
    final listed = econ.listed;
    final matchesMin = entered != null && entered == econ.minimumReward;
    final block = listed != null && entered == listed.reward
        ? listed.economics
        : matchesMin
        ? econ.minimumEconomics
        : econ.recommendedEconomics ?? econ.minimumEconomics;
    if (block == null) return const SizedBox.shrink();

    final travelerReward = Money.eurCentsOrNull(block['traveler_reward_minor']);
    final platformFee = Money.eurCentsOrNull(block['platform_fee_minor']);
    final senderTotal = Money.eurCentsOrNull(block['sender_total_minor']);

    final matchesEntered =
        entered != null && entered == travelerReward?.minorUnits;

    return MoneyBreakdown(
      title: l.moneyBreakdownTitle,
      explainer: matchesEntered
          ? l.moneyRewardNotReduced
          : l.discoveryBreakdownNote,
      lines: [
        if (travelerReward != null)
          MoneyLine(
            label: hasBoost ? l.moneyBaseReward : l.moneyTravelerReceives,
            amount: travelerReward,
          ),
        if (platformFee != null)
          MoneyLine(label: l.moneyPlatformFee, amount: platformFee),
        if (senderTotal != null)
          MoneyLine.total(
            label: hasBoost ? l.moneyTotalExcludingBoost : l.moneyYouPay,
            amount: senderTotal,
          ),
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// Screen State Views (No candidates, Ineligible, Loading)
// ---------------------------------------------------------------------------

class _NoCandidatesView extends StatelessWidget {
  const _NoCandidatesView({required this.requestId, required this.onRefresh});

  final int requestId;
  final VoidCallback onRefresh;

  @override
  Widget build(BuildContext context) {
    final l = L.of(context);

    // Per J5 instruction: DO NOT show "Boost request" here.
    // Boost does not create compatibility or alter traveler ordering on Find Travelers.
    return ListView(
      padding: AppScrollPadding.page(context),
      children: [
        AppEmptyState(
          title: l.findTravelersEmptyTitle,
          body: l.findTravelersEmptyBody,
          icon: Icons.travel_explore_rounded,
          actionLabel: l.actionBack,
          onAction: () => context.openRequest(requestId),
          secondaryLabel: l.actionRefresh,
          onSecondary: onRefresh,
        ),
      ],
    );
  }
}

class _IneligibleView extends StatelessWidget {
  const _IneligibleView({required this.requestId, required this.reason});

  final int requestId;
  final IneligibleReason? reason;

  @override
  Widget build(BuildContext context) {
    final l = L.of(context);

    final (title, body, actionLabel, onAction) = switch (reason) {
      // The button opens the deposit checkout, so it says so. "Continue" named
      // the flow rather than the thing the sender has to do.
      IneligibleReason.awaitingDeposit => (
        l.depositTitle,
        l.findTravelersIneligibleAwaitingDeposit,
        l.findTravelersPayDeposit,
        () => context.openDeposit(requestId),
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
      padding: AppScrollPadding.page(context),
      children: [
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
