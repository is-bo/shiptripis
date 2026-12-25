/// What the pages of one delivery share: who may read it, how the two people
/// are named, and the rows for the other person, the parcel and its times.
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart' show toBeginningOfSentenceCase;

import '../../app/app_state.dart';
import '../../app/router.dart';
import '../../core/api/api_exception.dart';
import '../../core/format/locale_formats.dart';
import '../../core/format/sentences.dart';
import '../../core/session/session.dart';
import '../../core/time/place_clock.dart';
import '../../design/components/feedback.dart';
import '../../design/components/primitives.dart';
import '../../design/components/status.dart';
import '../../design/layout/app_scaffold.dart';
import '../../design/tokens.dart';
import '../../domain/deal.dart';
import '../../domain/delivery_request.dart' show ItemCategory;
import '../../domain/trip_position.dart';
import '../../l10n/app_localizations.dart';
import '../common/delivery_card.dart';
import '../common/formatters.dart';
import '../common/next_step.dart';

/// What people are called on these pages.
String firstNameOf(String? name) =>
    (name ?? '').trim().split(RegExp(r'\s+')).first;

/// The other person's first name, or what they are when there is none.
String otherPerson(L l, Deal deal, {required bool isSender}) {
  final name = firstNameOf(deal.counterparty?.name);
  if (name.isNotEmpty) return name;
  return isSender ? l.dealTheTraveler : l.dealTheSender;
}

/// The recipient's first name. The traveler has it only after pickup.
String recipientPerson(L l, Deal deal) {
  final name = firstNameOf(deal.recipient?.fullName);
  return name.isEmpty ? l.dealTheRecipient : name;
}

/// "Karim’s secret code", or the recipient's when they have no name here.
String recipientCodeTitle(L l, Deal deal) {
  final name = firstNameOf(deal.recipient?.fullName);
  return name.isEmpty ? l.wayCodeOfRecipient : l.wayCodeOf(name);
}

/// A sentence may open with "the traveler" when the server sent no name.
String asSentence(String words) => toBeginningOfSentenceCase(words);

String endpointCity(DealRouteEndpoint? endpoint) {
  if (endpoint == null) return '';
  if (endpoint.isAirport && (endpoint.parentName ?? '').isNotEmpty) {
    return endpoint.parentName!;
  }
  return endpoint.displayLabel.isNotEmpty
      ? endpoint.displayLabel
      : endpoint.name;
}

/// Whether two instants fall on one day of the clock at [zone].
bool isSameDay(DateTime a, DateTime b, [String? zone]) {
  final x = PlaceClock.wall(zone, a);
  final y = PlaceClock.wall(zone, b);
  return x.year == y.year && x.month == y.month && x.day == y.day;
}

/// "at 20:22", or "on Dec 23 at 20:22" when that is not today there.
String whenPhrase(
  L l,
  Locale locale,
  DateTime when, {
  required DateTime now,
  String? zone,
}) {
  final time = LocaleFormats.time(locale, when, zone: zone);
  return isSameDay(when, now, zone)
      ? l.wayWhenTime(time)
      : l.wayWhenDate(LocaleFormats.dayMonth(locale, when, zone: zone), time);
}

/// "23:22", with the day in front when that is not soon.
String shortWhen(
  Locale locale,
  DateTime when, {
  required DateTime now,
  String? zone,
}) => when.difference(now).inHours < 18
    ? LocaleFormats.time(locale, when, zone: zone)
    : LocaleFormats.dateTime(locale, when, zone: zone);

/// "Today" or "Dec 23".
String dayPhrase(
  L l,
  Locale locale,
  DateTime when, {
  required DateTime now,
  String? zone,
}) => isSameDay(when, now, zone)
    ? l.readyToday
    : LocaleFormats.dayMonth(locale, when, zone: zone);

/// The title, the line under it and the pill of a parcel on its way.
({String title, String? subtitle, StatusPill pill}) wayHead(
  BuildContext context,
  Deal deal,
  TripPosition position,
  DateTime now, {
  required bool isSender,
}) {
  final l = L.of(context);
  final locale = Localizations.localeOf(context);
  final leg = deal.route!.legs[position.legIndex];
  final mode = leg.mode.name;
  final name = otherPerson(l, deal, isSender: isSender);
  final city = endpointCity(leg.destination);
  final leaves = l.wayLeaves(
    mode,
    whenPhrase(
      l,
      locale,
      position.departAt,
      now: now,
      zone: leg.origin?.timeZone,
    ),
  );
  final until = l.wayUntil(
    shortWhen(
      locale,
      position.arriveAt,
      now: now,
      zone: leg.destination?.timeZone,
    ),
  );
  StatusPill chip(String label, StatusTone tone, IconData icon) =>
      StatusPill(label: label, tone: tone, icon: icon, compact: true);
  final waiting = chip(
    l.wayChipWaiting,
    StatusTone.action,
    Icons.hourglass_top_rounded,
  );

  var (title, subtitle, pill) = switch (position.moment) {
    TripMoment.before => (
      isSender ? l.wayHasParcel(name) : l.wayYouHaveParcel,
      leaves,
      chip(l.wayChipPicked, StatusTone.good, Icons.check_rounded),
    ),
    TripMoment.boarded => (
      isSender ? l.wayBoarded(name) : l.wayYouBoarded,
      leaves,
      chip(l.wayChipBoarded, StatusTone.good, Icons.check_rounded),
    ),
    TripMoment.moving => (
      l.wayMoving(mode, city),
      until,
      chip(l.wayChipMoving(mode), StatusTone.good, switch (leg.mode) {
        TransportMode.drive => Icons.directions_car_filled_rounded,
        TransportMode.sea => Icons.directions_boat_filled_rounded,
        _ => Icons.flight_rounded,
      }),
    ),
    TripMoment.waitingToLeave => (
      isSender ? l.wayAskLeft(mode, name) : l.wayYouAskLeft,
      null,
      waiting,
    ),
    TripMoment.waitingToArrive => (
      isSender ? l.wayAskArrived(mode, name) : l.wayYouAskArrived(mode),
      null,
      waiting,
    ),
    TripMoment.arrived => (
      isSender
          ? placeSentence(l.wayArrived(name, city))
          : placeSentence(l.wayYouArrived(city)),
      null,
      chip(l.wayChipArrived(mode), StatusTone.good, Icons.check_rounded),
    ),
  };
  final late = position.isLate;
  if (late &&
      position.moment != TripMoment.waitingToLeave &&
      position.moment != TripMoment.waitingToArrive) {
    title = isSender ? l.wayLate(name) : l.wayYouLate;
    pill = chip(l.wayChipLate, StatusTone.action, Icons.schedule_rounded);
  }
  return (title: asSentence(title), subtitle: subtitle, pill: pill);
}

/// Reads one delivery for one of its two people.
///
/// Loading, failure and "not yours" look the same on every page of it, and an
/// account that is on neither side learns nothing.
class DealGate extends ConsumerWidget {
  const DealGate({required this.dealId, required this.builder, super.key});

  final int dealId;
  final Widget Function(BuildContext context, Deal deal, bool isSender) builder;

  static bool canOpen(WidgetRef ref, Deal? deal) {
    final accountId = ref.watch(accountProvider.select((a) => a?.id));
    return accountId != null &&
        deal != null &&
        deal.moneyPerspectiveFor(accountId) != null;
  }

  static bool _isUnavailable(Object error) =>
      error is ApiException &&
      (error.kind == ApiFailureKind.forbidden ||
          error.kind == ApiFailureKind.notFound ||
          error.kind == ApiFailureKind.gone);

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Only the id: a profile refresh must not rebuild the whole Deal (K5).
    final accountId = ref.watch(accountProvider.select((a) => a?.id));
    void retry() => ref.invalidate(dealDetailProvider(dealId));
    return AsyncView<Deal>(
      value: ref.watch(dealDetailProvider(dealId)),
      onRetry: retry,
      error: (error) => _isUnavailable(error)
          ? const _DealUnavailable()
          : AppErrorState(error: error, onRetry: retry),
      loading: () => ListView(
        padding: AppScrollPadding.page(context),
        children: const [SkeletonDetail()],
      ),
      data: (deal) {
        if (accountId == null) return const SkeletonDetail();
        final perspective = deal.moneyPerspectiveFor(accountId);
        if (perspective == null) return const _DealUnavailable();
        return builder(context, deal, perspective.isSender);
      },
    );
  }
}

/// Pull to refresh a delivery and what sits beside it.
Future<void> refreshDeal(WidgetRef ref, int dealId) async => ref
  ..invalidate(dealDetailProvider(dealId))
  ..invalidate(dealProblemsProvider(dealId))
  ..invalidate(dealScheduleChangeProvider(dealId));

class _DealUnavailable extends StatelessWidget {
  const _DealUnavailable();

  @override
  Widget build(BuildContext context) {
    final l = L.of(context);
    return Semantics(
      container: true,
      liveRegion: true,
      child: ListView(
        padding: AppScrollPadding.page(context),
        children: [
          AppEmptyState(
            title: l.dealUnavailableTitle,
            body: l.dealUnavailableBody,
            icon: Icons.lock_outline_rounded,
            actionLabel: l.navHome,
            onAction: () => context.goNamed(Routes.home),
            secondaryLabel: context.canPop() ? l.actionBack : null,
            onSecondary: context.canPop() ? () => context.pop() : null,
          ),
        ],
      ),
    );
  }
}

/// The other person: opens their profile, with the conversation at the end.
class PersonRow extends StatelessWidget {
  const PersonRow({
    required this.deal,
    required this.isSender,
    this.showChat = true,
    super.key,
  });

  final Deal deal;
  final bool isSender;
  final bool showChat;

  static bool shows(Deal deal) =>
      (deal.counterparty?.name.trim().isNotEmpty ?? false) ||
      deal.matchId != null;

  @override
  Widget build(BuildContext context) {
    final l = L.of(context);
    final person = deal.counterparty;
    final name = person?.name.trim() ?? '';
    final role = isSender ? l.dealYourTraveler : l.dealYourSender;
    final profileId = person?.publicProfileId ?? '';
    final matchId = deal.matchId;
    final row = AppRow(
      title: name.isEmpty ? role : name,
      subtitle: name.isEmpty ? null : role,
      leading: AppAvatar(
        initials: initialsFor(name),
        name: name,
        photo: person?.photo,
      ),
      trailing: const SizedBox.shrink(),
      onTap: profileId.isEmpty ? null : () => context.openPerson(profileId),
    );
    if (!showChat || matchId == null) return row;
    final chatPill = AppButton(
      label: l.dealChatPill,
      icon: Icons.chat_bubble_outline_rounded,
      variant: AppButtonVariant.secondary,
      expand: false,
      onPressed: () => context.openChatThread(matchId, dealId: deal.id),
    );
    return LayoutBuilder(
      builder: (context, constraints) {
        if (constraints.maxWidth >=
            MediaQuery.textScalerOf(context).scale(270)) {
          return Row(
            children: [
              Expanded(child: row),
              const SizedBox(width: AppSpace.sm),
              chatPill,
            ],
          );
        }
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            row,
            Padding(
              padding: const EdgeInsets.only(bottom: AppSpace.sm),
              child: Align(
                alignment: AlignmentDirectional.centerStart,
                child: chatPill,
              ),
            ),
          ],
        );
      },
    );
  }
}

/// The parcel on one line: its photo when this phone has it, its name, its
/// way and its weight.
class ParcelRow extends StatelessWidget {
  const ParcelRow({required this.deal, this.onTap, super.key});

  final Deal deal;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final l = L.of(context);
    final (from, to) = dealRouteLabels(deal);
    return AppRow(
      title: dealParcelName(l, deal),
      subtitle: [
        if ((from ?? '').isNotEmpty && (to ?? '').isNotEmpty)
          routeWords(Localizations.localeOf(context), from!, to!),
        if (deal.parcel?.weightKg case final kg?) formatWeight(context, kg),
      ].join('  ·  '),
      leading: ParcelThumb(
        requestId: deal.deliveryRequestId,
        category: deal.parcel?.category ?? ItemCategory.unknown,
        size: 52,
      ),
      onTap: onTap,
    );
  }
}

/// A second way on, over a dark page: words alone, in that page's ink.
class QuietLink extends StatelessWidget {
  const QuietLink({
    required this.label,
    required this.color,
    required this.onPressed,
    super.key,
  });

  final String label;
  final Color color;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) => TextButton(
    style: TextButton.styleFrom(foregroundColor: color),
    onPressed: onPressed,
    child: Text(label),
  );
}

/// A page too short, or with text too large, for what a taller one shows
/// around its main content.
bool isShortPage(BuildContext context) =>
    MediaQuery.sizeOf(context).height < 640 ||
    MediaQuery.textScalerOf(context).scale(1) > 1.2;
