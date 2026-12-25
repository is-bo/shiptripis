/// One trip.
///
/// For the traveler who owns it, the page says one thing: what the trip needs
/// now. Two parcels to collect, are you on the plane, have a good flight,
/// three parcels to give. The parcels are listed under it, the one step to
/// take is the button at the foot, and everything else about the trip is one
/// press away (`trip_details_page.dart`, `trip_requests_page.dart`).
///
/// A trip that is not published yet shows what stands in the way instead: a
/// "Publish" button that fails with a shrug is worse than no button.
///
/// The leg projection differs by viewer: the owner gets `distance_meters`, a
/// counterparty gets a `distance_band` in its place. `JourneyLeg.isOwnerView`
/// records which arrived, and this screen branches rather than assuming.
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/format/sentences.dart';
import '../../app/app_state.dart';
import '../../app/router.dart';
import '../../core/format/locale_formats.dart';
import '../../core/money/local_prices.dart';
import '../../core/session/session.dart';
import '../../core/time/clock.dart';
import '../../design/components/feedback.dart';
import '../../design/components/navigation.dart';
import '../../design/components/primitives.dart';
import '../../design/components/route.dart';
import '../../design/components/status.dart';
import '../../design/layout/app_scaffold.dart';
import '../../design/tokens.dart';
import '../../domain/canonical_place.dart';
import '../../domain/deal.dart';
import '../../domain/delivery_request.dart' show ItemCategory;
import '../../domain/journey.dart';
import '../../domain/location.dart';
import '../../domain/offer.dart';
import '../../domain/progress.dart';
import '../../l10n/app_localizations.dart';
import '../common/delivery_card.dart';
import '../common/next_step.dart';
import '../common/status_copy.dart';
import '../home/setup_prompt.dart';
import 'journey_create_screen.dart' show AutoPublishChoice, TripRequirements;
import 'journey_labels.dart';
import 'journey_route_steps.dart' show QuietHeading;
import 'progress_actions.dart';
import 'progress_widgets.dart';
import 'trip_details_page.dart';
import 'trip_moment.dart';
import 'trip_requests_page.dart';

class JourneyDetailScreen extends ConsumerStatefulWidget {
  const JourneyDetailScreen({
    required this.journeyId,
    this.askLegId,
    this.askKind,
    this.askLate = false,
    super.key,
  });

  final int journeyId;

  /// Set by a reminder: open the question for this leg as a sheet.
  final int? askLegId;
  final ProgressKind? askKind;

  /// Set by the reminder's "I'm running late" button: the delay sheet opens
  /// instead of the question, when the server allows a new time.
  final bool askLate;

  @override
  ConsumerState<JourneyDetailScreen> createState() =>
      _JourneyDetailScreenState();
}

class _JourneyDetailScreenState extends ConsumerState<JourneyDetailScreen>
    with JourneyActions {
  bool _askHandled = false;

  /// This visit published the journey, rather than opening one already live.
  bool _justPublished = false;

  /// The last report that did not go through, in words.
  String? _reportFailure;
  String? _stopFilter;

  @override
  int get journeyId => widget.journeyId;

  @override
  void onPublished() => setState(() => _justPublished = true);

  /// A reminder opens its question as a sheet, once, and only while the server
  /// still offers that step: an answered or out-of-date reminder lands on the
  /// stepper and shows what is true now.
  void _maybeAsk(JourneyProgress progress) {
    final legId = widget.askLegId;
    final kind = widget.askKind;
    if (_askHandled || legId == null || kind == null) return;
    _askHandled = true;
    LegProgress? leg;
    for (final candidate in progress.legs) {
      if (candidate.legId == legId) leg = candidate;
    }
    if (leg == null) return;
    // "I'm running late" asks for a new time, not for the question. A reminder
    // that outlived its estimate leaves the question as it always was.
    if (widget.askLate &&
        (leg.canEstimateDeparture || leg.canEstimateArrival)) {
      final delayLeg = leg;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        showDelaySheet(
          context,
          journeyId: widget.journeyId,
          leg: delayLeg,
          serverTime: progress.serverTime,
        );
      });
      return;
    }
    final questionLeg = leg;
    final offered = questionLeg.nextActions.any(
      (a) => a.kind == kind && a.canReportNow,
    );
    if (!offered) return;
    final event = questionLeg.event(kind);
    final (zone, place) = kind == ProgressKind.arrived
        ? (questionLeg.destinationTimeZone, questionLeg.destinationName)
        : (questionLeg.originTimeZone, questionLeg.originName);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      showProgressQuestionSheet(
        context,
        journeyId: widget.journeyId,
        legId: legId,
        kind: kind,
        mode: questionLeg.mode,
        place: place,
        zone: zone,
        scheduledAt: event?.scheduledAt,
        expectedAt: event?.expectedAt,
        leg: questionLeg,
        serverTime: progress.serverTime,
      );
    });
  }

  Future<void> _report(Future<String?> Function() action, String done) async {
    setState(() {
      busy = true;
      _reportFailure = null;
    });
    final failure = await action();
    if (!mounted) return;
    setState(() {
      busy = false;
      _reportFailure = failure;
    });
    if (failure == null) AppSnack.success(context, done);
  }

  void _openDetails() => Navigator.of(context).push(
    MaterialPageRoute<void>(
      builder: (_) => TripDetailsPage(journeyId: journeyId),
    ),
  );

  void _openRequests({required bool live}) => Navigator.of(context).push(
    MaterialPageRoute<void>(
      builder: (_) => TripRequestsPage(journeyId: journeyId, live: live),
    ),
  );

  void _findParcels() => context.openBrowseRequests(carryJourneyId: journeyId);

  void _runningLate(TripMoment moment, LegProgress leg) => showDelaySheet(
    context,
    journeyId: journeyId,
    leg: leg,
    serverTime: moment.progress?.serverTime,
  );

  @override
  Widget build(BuildContext context) {
    final l = L.of(context);
    final account = ref.watch(accountProvider);
    final value = ref.watch(journeyDetailProvider(journeyId));
    if (widget.askLegId != null && !_askHandled) {
      ref.listen(journeyProgressProvider(journeyId), (_, next) {
        final value = next.value;
        if (value != null) _maybeAsk(value);
      });
      final already = ref.read(journeyProgressProvider(journeyId)).value;
      if (already != null) _maybeAsk(already);
    }

    final journey = value.value;
    final owner =
        account != null && journey != null && journey.travelerId == account.id;
    if (!owner) {
      return AppScaffold(
        topBar: AppTopBar(
          title: l.journeyTitle,
          showBack: true,
          showTitle: journey != null,
        ),
        body: _refreshable(
          AsyncView<Journey>(
            value: value,
            onRetry: () => ref.invalidate(journeyDetailProvider(journeyId)),
            loading: () => ListView(
              padding: AppScrollPadding.page(context),
              children: const [SkeletonDetail()],
            ),
            data: (data) => ListView(
              padding: AppScrollPadding.page(context),
              children: _publicContent(context, l, data),
            ),
          ),
        ),
      );
    }

    final published = !journey.status.isEditable;
    final carried = published
        ? carriedParcels(ref, journeyId: journeyId, viewerId: account.id)
        : (parcels: const <CarriedParcel>[], loading: false, error: null);
    final progress = journey.status.isLive
        ? ref.watch(journeyProgressProvider(journeyId))
        : null;
    final asks = published
        ? openAsks(
            ref.watch(matchesProvider).value ?? const <Match>[],
            journeyId,
            account.id,
          )
        : const <Match>[];
    final moment = TripMoment.read(
      journey: journey,
      parcels: carried.parcels,
      progress: progress?.value,
      now: progress?.value?.serverTime ?? ref.read(clockProvider)(),
    );
    final headline = _headline(
      context,
      l,
      moment,
      kycVerified: account.isKycVerified,
    );

    return AppScaffold(
      topBar: AppTopBar(
        title: headline.title,
        subtitle: headline.body,
        showBack: true,
        middle: TripMomentTag(moment),
        actions: [
          AppIconButton(
            icon: Icons.more_horiz_rounded,
            label: l.tripTabDetails,
            onPressed: _openDetails,
          ),
        ],
      ),
      body: _refreshable(
        ListView(
          padding: AppScrollPadding.pageWithFooter(context),
          children: _ownerContent(
            context,
            l,
            moment: moment,
            carried: carried,
            progress: progress,
            asks: asks,
            viewerId: account.id,
            kycVerified: account.isKycVerified,
          ),
        ),
      ),
      footer: _footer(l, moment, kycVerified: account.isKycVerified),
    );
  }

  Widget _refreshable(Widget child) => RefreshIndicator(
    onRefresh: () async => refreshJourney(ref, journeyId),
    child: child,
  );

  /// Checks still to come, after which the server posts the trip itself.
  static bool _goesLiveByItself(Journey journey, {required bool kycVerified}) =>
      journey.autoPublish && journey.awaitsChecks(kycVerified: kycVerified);

  /// The one thing the page says, and the line under it.
  ({String title, String? body}) _headline(
    BuildContext context,
    L l,
    TripMoment moment, {
    required bool kycVerified,
  }) {
    final journey = moment.journey;
    final open = moment.parcels
        .where((p) => p.step.stage != DeliveryStage.delivered)
        .length;
    String? told() => open == 0 ? null : l.tripWeTellSenders(open);
    switch (moment.stage) {
      case TripStage.draft:
        return (
          title: l.tripPublishChecklistTitle,
          body: _goesLiveByItself(journey, kycVerified: kycVerified)
              ? l.tripAutoPublishChecklistBody
              : l.tripPublishChecklistBody,
        );
      case TripStage.finished:
        return (
          title: journey.status == JourneyStatus.completed
              ? l.tripFinishedTitle
              : l.tripTabDetails,
          body: null,
        );
      case TripStage.collecting:
        return (
          title: l.tripToCollectTitle(
            moment.at(DeliveryStage.toCollect).length,
          ),
          body: null,
        );
      case TripStage.leaving || TripStage.arriving:
        final step = moment.step!;
        return (
          title: progressQuestionLabel(l, step.leg.mode, step.kind, ''),
          body: told(),
        );
      case TripStage.moving:
        final leg = moment.leg;
        final arrives = moment.legProgress?.expectedArriveAt ?? leg?.arriveAt;
        final flight = leg?.mode == TransportMode.flight;
        final time = arrives == null
            ? null
            : LocaleFormats.time(
                Localizations.localeOf(context),
                arrives,
                zone: leg?.destinationPlace?.timeZone,
              );
        return (
          title: flight ? l.tripGoodFlight : l.tripGoodTrip,
          body: time == null
              ? null
              : flight
              ? l.tripNothingUntilLanding(time)
              : l.tripNothingUntilArrival(time),
        );
      case TripStage.giving:
        return (
          title: l.tripToGiveTitle(
            moment.at(DeliveryStage.inPossession).length,
          ),
          body: null,
        );
      case TripStage.delivered:
        return (title: l.tripAllDelivered, body: null);
      case TripStage.quiet:
        final held = moment.at(DeliveryStage.inPossession).length;
        if (held > 0) return (title: l.tripYouHaveTitle(held), body: null);
        return moment.parcels.isEmpty
            ? (
                title: l.tripNoParcelsTitle,
                // Nobody can ask while the trip is paused.
                body: journey.isPaused ? null : l.tripNoParcelsBody,
              )
            : (title: l.tripNothingToDo, body: l.tripNothingToDoBody);
    }
  }

  List<Widget> _ownerContent(
    BuildContext context,
    L l, {
    required TripMoment moment,
    required ({List<CarriedParcel> parcels, bool loading, Object? error})
    carried,
    required AsyncValue<JourneyProgress>? progress,
    required List<Match> asks,
    required int viewerId,
    required bool kycVerified,
  }) {
    final c = context.colors;
    final journey = moment.journey;
    final live = journey.status.isLive;
    final waiting = asks.where((m) => m.awaitsViewer(viewerId)).length;
    final undoable = moment.progress == null
        ? null
        : undoableReport(moment.progress!);
    final late = moment.stage == TripStage.moving
        ? delayableLeg(moment.progress!)
        : null;
    final legs = journey.legs;
    final legIndex = moment.leg == null ? -1 : legs.indexOf(moment.leg!);
    const gap = SizedBox(height: AppSpace.md);

    final requests = AppRow(
      key: const ValueKey('trip-requests'),
      icon: Icons.mark_email_unread_outlined,
      title: l.tripTabOffers,
      subtitle: waiting > 0 ? l.tripCardAsksWaiting(waiting) : null,
      subtitleColor: c.attention,
      onTap: () => _openRequests(live: live),
    );

    return [
      if (journey.isPaused) ...[
        _PausedBanner(journey: journey, busy: busy, onResume: resume),
        gap,
      ],
      if (legs.isNotEmpty)
        AppCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (legs.length > 1) ...[
                Text(
                  l.tripLegOf(legIndex + 1, legs.length),
                  style: Theme.of(
                    context,
                  ).textTheme.bodySmall?.copyWith(color: c.textSecondary),
                ),
                const SizedBox(height: AppSpace.sm),
              ],
              TripMomentTimes(moment),
            ],
          ),
        ),
      if (progress != null && !progress.hasValue && progress.hasError) ...[
        gap,
        InlineFailure(
          error: progress.error!,
          onRetry: () => ref.invalidate(journeyProgressProvider(journeyId)),
        ),
      ],
      if (_justPublished) PublishedRoutePrompt.journey(journey: journey),
      if (waiting > 0) ...[
        gap,
        AppRowCard(children: [requests]),
      ],
      if (moment.stage == TripStage.draft) ...[
        gap,
        TripRequirements(
          journey: journey,
          kycVerified: kycVerified,
          onOpenKyc: () => context.openKyc(),
          onOpenLegProof: (leg) => context.openLegProof(journeyId, leg.id),
        ),
        if (journey.awaitsChecks(kycVerified: kycVerified)) ...[
          gap,
          AutoPublishChoice(journey: journey),
        ],
      ],
      if (carried.error != null) ...[
        gap,
        InlineFailure(
          error: carried.error!,
          onRetry: () => ref
            ..invalidate(currentDealsProvider)
            ..invalidate(dealHistoryProvider),
        ),
      ] else if (carried.loading) ...[
        gap,
        const SkeletonCardList(count: 2),
      ] else
        ..._parcels(l, moment),
      if (undoable != null) ...[
        gap,
        UndoReportRow(
          label: progressStepLabel(l, undoable.leg.mode, undoable.report.kind),
          busy: busy,
          onUndo: () => _report(
            () => undoProgress(
              ref,
              context,
              journeyId: journeyId,
              progressId: undoable.report.id,
            ),
            l.progressUndone,
          ),
        ),
      ],
      gap,
      AppRowCard(
        children: [
          if (late != null)
            AppRow(
              icon: Icons.schedule_rounded,
              title: l.progressRunningLate,
              onTap: busy ? null : () => _runningLate(moment, late),
            ),
          if (moment.stage != TripStage.draft && waiting == 0) requests,
          if (live && !_offersParcelSearch(moment))
            AppRow(
              icon: Icons.search_rounded,
              title: l.tripFindParcels,
              onTap: _findParcels,
            ),
          AppRow(
            icon: Icons.receipt_long_outlined,
            title: l.tripTabDetails,
            subtitle: switch (expectedEarnings(moment.parcels)) {
              [] => null,
              final earnings => l.tripYouEarn(
                earnings
                    .map((m) => m.textFor(context, MoneySide.earns))
                    .join(' + '),
              ),
            },
            onTap: _openDetails,
          ),
        ],
      ),
    ];
  }

  /// The parcels of the trip: first the ones in play, what needs a hand at the
  /// top, then the ones that wait on someone else, then the delivered ones.
  List<Widget> _parcels(L l, TripMoment moment) {
    final journey = moment.journey;
    final stops = journey.legs.length > 1 && moment.parcels.isNotEmpty
        ? _stopCities(journey)
        : const <String>[];
    final stop = stops.contains(_stopFilter) ? _stopFilter : null;
    final visible = [
      for (final parcel in moment.parcels)
        if (stop == null || _dealAtStop(parcel.deal, stop)) parcel,
    ];
    final inPlay = [
      for (final stage
          in moment.stage == TripStage.giving
              ? const [
                  DeliveryStage.issue,
                  DeliveryStage.inPossession,
                  DeliveryStage.toCollect,
                ]
              : const [
                  DeliveryStage.issue,
                  DeliveryStage.toCollect,
                  DeliveryStage.inPossession,
                ])
        ...visible.where((p) => p.step.stage == stage),
    ];
    List<CarriedParcel> at(DeliveryStage stage) => [
      ...visible.where((p) => p.step.stage == stage),
    ];
    Widget card(List<CarriedParcel> parcels) => AppRowCard(
      children: [
        for (final parcel in parcels)
          _ParcelRow(parcel: parcel, moment: moment),
      ],
    );

    return [
      if (stops.length > 1)
        Padding(
          padding: const EdgeInsets.only(top: AppSpace.md),
          child: Wrap(
            spacing: AppSpace.sm,
            runSpacing: AppSpace.xs,
            children: [
              for (final (key, label, value) in [
                ('all', l.tripStopAll, null),
                for (final city in stops) (city, city, city),
              ])
                ChoiceChip(
                  key: ValueKey('trip-stop-$key'),
                  label: Text(label),
                  selected: stop == value,
                  onSelected: (_) => setState(() => _stopFilter = value),
                ),
            ],
          ),
        ),
      if (stop != null && visible.isEmpty)
        Padding(
          padding: const EdgeInsets.only(top: AppSpace.md),
          child: HintLine(text: l.tripDeliveriesStopEmpty),
        ),
      if (inPlay.isNotEmpty) ...[
        const SizedBox(height: AppSpace.md),
        card(inPlay),
      ],
      for (final (label, group) in [
        (
          l.tripGroupAwaitingConfirmation,
          at(DeliveryStage.awaitingConfirmation),
        ),
        (l.tripGroupDelivered, at(DeliveryStage.delivered)),
      ])
        if (group.isNotEmpty) ...[
          const SizedBox(height: AppSpace.xxl),
          QuietHeading(l.tripGroupHeader(label, group.length)),
          card(group),
        ],
    ];
  }

  /// A trip with nothing on it has one useful button: look for parcels.
  bool _offersParcelSearch(TripMoment moment) =>
      moment.stage == TripStage.quiet &&
      moment.parcels.isEmpty &&
      !moment.journey.isPaused &&
      !(moment.step?.canReport ?? false);

  Widget? _footer(L l, TripMoment moment, {required bool kycVerified}) {
    final journey = moment.journey;
    if (moment.stage == TripStage.draft) {
      if (_goesLiveByItself(journey, kycVerified: kycVerified)) return null;
      // Disabled rather than hidden: the traveller should see that publishing
      // is the goal, and the steps above say what stands in the way.
      return AppButton(
        label: l.journeyPublish,
        isLoading: busy,
        onPressed: journey.awaitsChecks(kycVerified: kycVerified)
            ? null
            : publish,
      );
    }
    if (!journey.status.isLive) return null;
    if (_offersParcelSearch(moment)) {
      return AppButton(
        label: l.tripFindParcels,
        icon: Icons.search_rounded,
        onPressed: _findParcels,
      );
    }

    final locale = Localizations.localeOf(context);
    final delayed = moment.progress == null
        ? null
        : delayableLeg(moment.progress!);
    final late = delayed == null || moment.stage == TripStage.moving
        ? null
        : AppButton(
            label: l.progressRunningLate,
            variant: AppButtonVariant.tertiary,
            onPressed: busy ? null : () => _runningLate(moment, delayed),
          );
    final hands = switch (moment.stage) {
      TripStage.collecting => _firstWith(moment, NextAction.confirmCollection),
      TripStage.giving => _firstWith(moment, NextAction.confirmDelivery),
      _ => null,
    };

    final step = moment.step;
    final Widget? main;
    String? hint;
    if (hands != null) {
      final name = hands.deal.counterparty?.name.trim() ?? '';
      main = AppButton(
        label: moment.stage == TripStage.giving
            ? l.tripGiveParcel(dealParcelName(l, hands.deal))
            : name.isEmpty
            ? nextActionLabel(l, hands.step.action!)
            : l.tripWithPerson(name),
        onPressed: () =>
            openNextAction(context, hands.deal, hands.step.action!),
      );
    } else if (step != null &&
        moment.stage != TripStage.collecting &&
        moment.stage != TripStage.giving) {
      main = AppButton(
        label: progressYesLabel(l, step.leg.mode, step.kind),
        icon: step.kind == ProgressKind.arrived
            ? progressStepIcon(step.leg.mode, step.kind)
            : null,
        isLoading: busy,
        onPressed: step.canReport
            ? () => _report(
                () => sendProgress(
                  ref,
                  context,
                  journeyId: journeyId,
                  legId: step.leg.legId,
                  kind: step.kind,
                ),
                l.progressSent,
              )
            : null,
      );
      String clock(DateTime at) {
        final (zone, city) = progressStepPlace(step.leg, step.kind);
        return progressClockTime(l, locale, at, zone: zone, city: city);
      }

      if (step.question?.snoozedUntil case final until?) {
        hint = l.progressSnoozedUntil(clock(until));
      } else if (step.availableAt case final at? when !step.canReport) {
        // A disabled button always says what would enable it.
        hint = l.progressAvailableFrom(clock(at));
      }
    } else {
      main = null;
    }
    if (main == null && late == null) return null;

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (_reportFailure != null) ...[
          InfoNotice(
            message: _reportFailure!,
            tone: StatusTone.bad,
            icon: Icons.error_outline_rounded,
          ),
          const SizedBox(height: AppSpace.md),
        ],
        ?main,
        if (hint != null) ...[
          const SizedBox(height: AppSpace.md),
          Text(
            hint,
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.bodyMedium?.copyWith(
              color: context.colors.textSecondary,
            ),
          ),
        ],
        ?late,
      ],
    );
  }

  static CarriedParcel? _firstWith(TripMoment moment, NextAction action) =>
      _byMeetingTime(
        moment.parcels.where((p) => p.step.action == action),
      ).firstOrNull;

  /// The public view: route and notes for anyone but the owner.
  List<Widget> _publicContent(BuildContext context, L l, Journey data) => [
    _Header(journey: data),
    const SizedBox(height: AppSpace.lg),
    SectionHeader(title: l.journeyRouteShape),
    AppCard(child: JourneyRouteLine(journey: data)),
    if (data.notes.isNotEmpty) ...[
      const SizedBox(height: AppSpace.lg),
      SectionHeader(title: l.journeyNotesLabel),
      AppCard(
        child: Text(data.notes, style: Theme.of(context).textTheme.bodyMedium),
      ),
    ],
  ];
}

/// Soonest meeting first; the ones with no time keep their place at the end.
List<CarriedParcel> _byMeetingTime(Iterable<CarriedParcel> parcels) =>
    [...parcels]..sort((a, b) {
      final (first, second) = (a.deal.agreedPickupAt, b.deal.agreedPickupAt);
      if (first == null || second == null) {
        return first == second ? 0 : (first == null ? 1 : -1);
      }
      return first.compareTo(second);
    });

/// One parcel of the trip, as one line to press. While parcels are being
/// collected a row is about the person to meet; after that, about the parcel.
class _ParcelRow extends StatelessWidget {
  const _ParcelRow({required this.parcel, required this.moment});

  final CarriedParcel parcel;
  final TripMoment moment;

  @override
  Widget build(BuildContext context) {
    final l = L.of(context);
    final c = context.colors;
    final deal = parcel.deal;
    final stage = parcel.step.stage;
    final name = deal.counterparty?.name.trim() ?? '';
    final item = dealParcelName(l, deal);
    final inPlay =
        stage == DeliveryStage.toCollect || stage == DeliveryStage.inPossession;
    final collecting =
        inPlay && moment.stage == TripStage.collecting && name.isNotEmpty;
    final held = stage == DeliveryStage.inPossession;

    final String subtitle;
    if (collecting && stage == DeliveryStage.toCollect) {
      subtitle = [_meeting(context, deal), item].join(' · ');
    } else if (collecting && held) {
      subtitle = [l.tripYouHaveIt, item].join(' · ');
    } else if (inPlay && moment.stage != TripStage.collecting) {
      subtitle = name.isEmpty
          ? dealSituation(l, deal, parcel.step)
          : stage == DeliveryStage.toCollect
          ? personSentence(l.situationCollectFrom(name))
          : l.tripDeliveryFrom(name);
    } else {
      subtitle = [
        if (name.isNotEmpty) l.tripDeliveryFrom(name),
        dealSituation(l, deal, parcel.step),
      ].join(' · ');
    }
    final done =
        stage == DeliveryStage.delivered ||
        (held && moment.stage != TripStage.giving);
    return AppRow(
      key: ValueKey('trip-delivery-${deal.id}'),
      leading: ParcelThumb(
        requestId: deal.deliveryRequestId,
        category: deal.parcel?.category ?? ItemCategory.unknown,
        size: 48,
      ),
      title: collecting ? name : item,
      subtitle: subtitle,
      subtitleColor: stage == DeliveryStage.issue
          ? c.attention
          : collecting && held
          ? c.success
          : null,
      trailing: done
          ? Icon(
              Icons.check_circle_rounded,
              size: AppIconSize.large,
              color: c.success,
            )
          : null,
      onTap: () => context.openDeal(deal.id),
    );
  }

  /// "Meet by Dec 22, 10:00, Jijel": the latest moment to collect, or that
  /// they still have to say.
  String _meeting(BuildContext context, Deal deal) {
    final l = L.of(context);
    final at = deal.agreedPickupAt;
    if (at == null) return l.journeyMeetInChat;
    final city = deal.pickupCity?.trim() ?? '';
    final leg = moment.journey.legs
        .where((leg) => legCity(leg, origin: true) == city)
        .firstOrNull;
    final meetBy = l.parcelMeetBy(
      LocaleFormats.dateTime(
        Localizations.localeOf(context),
        at,
        zone: (leg ?? moment.leg)?.originPlace?.timeZone,
      ),
    );
    return city.isEmpty ? meetBy : l.tripTimeAndPlace(meetBy, city);
  }
}

List<String> _stopCities(Journey journey) {
  final cities = <String>[];
  final seen = <String>{};
  void add(String raw) {
    final city = raw.trim();
    if (city.isEmpty) return;
    if (seen.add(city.toLowerCase())) cities.add(city);
  }

  for (final leg in journey.legs) {
    add(_stopCity(leg.originPlace, leg.origin));
    add(_stopCity(leg.destinationPlace, leg.destination));
  }
  return cities;
}

String _stopCity(CanonicalPlace? place, AppLocation? location) {
  final locality = place?.matchingLocalityName?.trim() ?? '';
  if (locality.isNotEmpty) return locality;
  if (place != null) return place.name.trim();
  return location?.coarseLabel.trim() ?? '';
}

bool _dealAtStop(Deal deal, String stop) {
  String norm(String? value) => (value ?? '').trim().toLowerCase();
  final city = norm(stop);
  return city.isNotEmpty &&
      (norm(deal.pickupCity) == city || norm(deal.deliveryCity) == city);
}

/// What the public view opens with: the route, the day and the state.
class _Header extends StatelessWidget {
  const _Header({required this.journey});

  final Journey journey;

  @override
  Widget build(BuildContext context) {
    final l = L.of(context);
    final copy = journeyStatusCopy(context, journey.status);
    final locale = Localizations.localeOf(context);
    final departure = journey.firstDeparture;

    return AppCard(
      accent: copy.tone,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  l.journeyLegCount(journey.legs.length),
                  style: Theme.of(context).textTheme.labelSmall?.copyWith(
                    color: context.colors.textTertiary,
                  ),
                ),
              ),
              StatusPill(
                label: copy.label,
                tone: copy.tone,
                icon: copy.icon,
                compact: true,
              ),
            ],
          ),
          const SizedBox(height: AppSpace.md),
          RouteSummary(
            from: journeyStartLabel(journey),
            to: journeyDestinationLabel(journey),
          ),
          if (departure != null) ...[
            const SizedBox(height: AppSpace.md),
            Text(
              LocaleFormats.dateTime(
                locale,
                departure,
                zone: journey.legs.first.originPlace?.timeZone,
              ),
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                color: context.colors.textSecondary,
              ),
            ),
          ],
          if (journey.status.isEditable) ...[
            const SizedBox(height: AppSpace.md),
            Text(
              l.journeyDraftNextSteps,
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                color: context.colors.textTertiary,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// The journey is out of discovery, and who can bring it back.
///
/// A traveller's own pause has a Resume button. A staff pause does not, and
/// never says why: the reason stays with staff, and the traveller is told to
/// contact support.
class _PausedBanner extends StatelessWidget {
  const _PausedBanner({
    required this.journey,
    required this.busy,
    required this.onResume,
  });

  final Journey journey;
  final bool busy;
  final VoidCallback onResume;

  @override
  Widget build(BuildContext context) {
    final l = L.of(context);
    final byStaff = journey.isPausedByStaff;

    // Only support can resume a staff pause, so the banner offers the way to
    // reach support.
    return InfoNotice(
      title: l.journeyPausedBannerTitle,
      message: byStaff ? l.journeyPausedStaffBody : l.journeyPausedBannerBody,
      tone: StatusTone.waiting,
      icon: Icons.pause_circle_outline_rounded,
      actionLabel: byStaff ? l.actionContactSupport : l.journeyResumeAction,
      onAction: byStaff
          ? () => context.openSupport()
          : busy
          ? null
          : onResume,
    );
  }
}
