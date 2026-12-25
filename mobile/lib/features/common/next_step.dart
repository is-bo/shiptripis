/// What a delivery means to the person looking at it, and what they do next.
///
/// One reading of a Deal, shared by Home, My parcels, the trip dashboard and
/// the delivery screen, so a delivery says the same thing wherever it is
/// opened. It only reads what the server published: the status, the
/// `attention` permissions and the open-problem flag. It decides nothing the
/// server did not state, and the screens it opens re-check everything.
library;

import 'package:flutter/material.dart';

import '../../core/format/locale_formats.dart';
import '../../core/format/sentences.dart';
import '../../app/router.dart';
import '../../design/components/status.dart';
import '../../design/icons.dart';
import '../../domain/deal.dart';
import '../../domain/delivery_request.dart';
import '../../l10n/app_localizations.dart';
import '../requests/request_labels.dart';
import 'status_copy.dart';

/// The viewer's side of one delivery.
enum Perspective { sending, carrying }

/// Where a delivery stands, from the viewer's side. The trip dashboard groups
/// a traveler's deliveries by it.
enum DeliveryStage {
  /// Accepted, but a payment or the recipient's details are still missing.
  awaitingConfirmation,

  /// Ready to be handed from the sender to the traveler.
  toCollect,

  /// Collected and not yet delivered.
  inPossession,

  /// Delivered with the recipient's code (protection or completed).
  delivered,

  /// A problem or a dispute is open.
  issue,

  /// Cancelled, expired or refunded.
  closed,
}

/// The one thing the viewer can do next, when there is one.
enum NextAction {
  pay,
  addRecipient,
  checkNewPhoto,
  showPickupCode,
  confirmCollection,
  showDeliveryCode,
  confirmDelivery,
  viewIssue,
  rate,
}

@immutable
class DealNextStep {
  const DealNextStep({
    required this.perspective,
    required this.stage,
    this.action,
  });

  final Perspective perspective;
  final DeliveryStage stage;
  final NextAction? action;

  bool get isSending => perspective == Perspective.sending;
}

/// Reads one Deal for one viewer.
DealNextStep dealNextStep(Deal deal, int viewerId) {
  final perspective = deal.isSender(viewerId)
      ? Perspective.sending
      : Perspective.carrying;
  final sending = perspective == Perspective.sending;
  // A list row publishes the flags directly; a detail read carries the
  // handover and rating blocks those flags are computed from.
  final flags = deal.attention ?? _detailPermissions(deal);
  final status = deal.status;

  DealNextStep step(DeliveryStage stage, [NextAction? action]) =>
      DealNextStep(perspective: perspective, stage: stage, action: action);

  if (status.isFinished && status != DealStatus.completed) {
    return step(DeliveryStage.closed);
  }
  if (deal.openIssue ||
      deal.hasActiveDispute ||
      status == DealStatus.disputed) {
    return step(DeliveryStage.issue, NextAction.viewIssue);
  }
  if (status.needsFunding) {
    return step(
      DeliveryStage.awaitingConfirmation,
      sending ? NextAction.pay : null,
    );
  }
  if (status == DealStatus.funded && !(flags?.canActOnPickup ?? false)) {
    return step(
      DeliveryStage.awaitingConfirmation,
      sending ? NextAction.addRecipient : null,
    );
  }
  if (deal.pickupConfirmedAt == null &&
      (status == DealStatus.funded || status == DealStatus.pickupReady)) {
    final action = sending
        ? (flags?.canAnswerDifference ?? false)
              ? NextAction.checkNewPhoto
              : (flags?.canRevealPickupCode ?? false)
              ? NextAction.showPickupCode
              : null
        : ((flags?.canSubmitPickupCode ?? false) ||
              (flags?.canDeclareDifference ?? false))
        ? NextAction.confirmCollection
        : null;
    return step(DeliveryStage.toCollect, action);
  }
  if (deal.deliveryConfirmedAt == null &&
      (status == DealStatus.pickedUp ||
          status == DealStatus.inTransit ||
          status == DealStatus.deliveryReady)) {
    final action = sending
        ? (flags?.canRevealDeliveryCode ?? false)
              ? NextAction.showDeliveryCode
              : null
        : (flags?.canSubmitDeliveryCode ?? false)
        ? NextAction.confirmDelivery
        : null;
    return step(DeliveryStage.inPossession, action);
  }
  return step(
    DeliveryStage.delivered,
    (flags?.canRate ?? false) ? NextAction.rate : null,
  );
}

DealAttentionFlags? _detailPermissions(Deal deal) {
  final handover = deal.handover;
  final ratings = deal.ratings;
  if (handover == null && ratings == null) return null;
  return DealAttentionFlags(
    canRevealPickupCode: handover?.canRevealPickupCode ?? false,
    canSubmitPickupCode: handover?.canSubmitPickupCode ?? false,
    canRevealDeliveryCode: handover?.canRevealDeliveryCode ?? false,
    canSubmitDeliveryCode: handover?.canSubmitDeliveryCode ?? false,
    canDeclareDifference: handover?.canDeclareDifference ?? false,
    canAnswerDifference: handover?.canAnswerDifference ?? false,
    canRate: ratings?.canRate ?? false,
  );
}

/// The short sentence for where the delivery stands, worded for the viewer.
String dealSituation(L l, Deal deal, DealNextStep step) {
  final name = deal.counterparty?.name ?? '';
  final sending = step.isSending;
  return switch (step.stage) {
    DeliveryStage.awaitingConfirmation =>
      step.action == NextAction.pay
          ? l.situationBalancePaymentNeeded
          : step.action == NextAction.addRecipient
          ? l.situationRecipientNeeded
          : deal.status.needsFunding
          ? l.situationWaitingSenderPayment
          : sending
          ? l.situationWaitingRecipient
          : l.situationWaitingSenderRecipient,
    DeliveryStage.toCollect =>
      step.action == NextAction.checkNewPhoto
          ? (name.isEmpty
                ? l.situationNewPhoto
                : personSentence(l.situationNewPhotoNamed(name)))
          : sending
          ? (name.isEmpty
                ? l.situationReadyForPickup
                : l.situationMeetTraveler(name))
          : (name.isEmpty
                ? l.situationToCollect
                : personSentence(l.situationCollectFrom(name))),
    DeliveryStage.inPossession =>
      sending
          ? l.situationOnTheWay
          : step.action == NextAction.confirmDelivery
          ? l.situationHandToRecipient
          : l.situationInYourCare,
    DeliveryStage.delivered =>
      deal.status == DealStatus.completed
          ? l.situationCompleted
          : sending
          ? l.situationDelivered
          : l.situationDeliveredPayoutPending,
    DeliveryStage.issue => l.situationProblemReported,
    DeliveryStage.closed => l.situationClosed,
  };
}

/// [dealSituation] as a badge: the tone says whose move it is (yours, theirs,
/// done, a problem), the icon says what kind of step it is.
StatusCopy dealSituationCopy(L l, Deal deal, DealNextStep step) => StatusCopy(
  label: dealSituation(l, deal, step),
  tone: switch (step.stage) {
    DeliveryStage.delivered => StatusTone.good,
    DeliveryStage.issue => StatusTone.bad,
    DeliveryStage.closed => StatusTone.neutral,
    _ when step.action != null => StatusTone.action,
    DeliveryStage.inPossession => StatusTone.progress,
    _ => StatusTone.waiting,
  },
  icon: switch (step.stage) {
    DeliveryStage.awaitingConfirmation =>
      step.action == NextAction.pay
          ? Icons.credit_card_rounded
          : Icons.person_add_alt_1_rounded,
    DeliveryStage.toCollect => Icons.handshake_rounded,
    DeliveryStage.inPossession => Icons.inventory_2_rounded,
    DeliveryStage.delivered => Icons.check_circle_rounded,
    DeliveryStage.issue => Icons.report_problem_rounded,
    DeliveryStage.closed => Icons.block_rounded,
  },
  glyph: step.stage == DeliveryStage.inPossession ? WasslaGlyph.send : null,
);

/// The label of the button that performs [action].
String nextActionLabel(L l, NextAction action) => switch (action) {
  NextAction.pay => l.nextActionPay,
  NextAction.addRecipient => l.nextActionAddRecipient,
  NextAction.checkNewPhoto => l.nextActionCheckNewPhoto,
  NextAction.showPickupCode => l.nextActionShowPickupCode,
  NextAction.confirmCollection => l.nextActionConfirmCollection,
  NextAction.showDeliveryCode => l.nextActionShowDeliveryCode,
  NextAction.confirmDelivery => l.nextActionConfirmDelivery,
  NextAction.viewIssue => l.nextActionViewIssue,
  NextAction.rate => l.nextActionRate,
};

/// Opens the screen that performs [action] on [deal]. The screen re-reads
/// the deal and the server decides; this only chooses where to go.
void openNextAction(BuildContext context, Deal deal, NextAction action) {
  switch (action) {
    case NextAction.pay:
      context.openDealPayment(deal.id);
    case NextAction.addRecipient:
      context.openRecipient(deal.id);
    case NextAction.checkNewPhoto:
    case NextAction.showPickupCode:
    case NextAction.confirmCollection:
      context.openPickup(deal.id);
    case NextAction.showDeliveryCode:
    case NextAction.confirmDelivery:
      context.openDelivery(deal.id);
    case NextAction.viewIssue:
      final dispute = deal.dispute;
      if (dispute != null && dispute.isActive) {
        context.openDispute(dispute.id);
      } else {
        context.openDeal(deal.id);
      }
    case NextAction.rate:
      context.openRate(deal.id);
  }
}

/// The parcel's name as people say it: the sender's title, else the category.
String dealParcelName(L l, Deal deal) {
  final parcel = deal.parcel;
  if (parcel == null) return l.parcelFallbackName;
  final title = parcel.title.trim();
  if (title.isEmpty) return itemCategoryLabel(l, parcel.category);
  // "2 T-shirts" typed in Latin letters would read "T-shirts 2" in Arabic.
  return l.localeName.startsWith('ar') &&
          RegExp(r'^\d+ [A-Za-zÀ-ÿ]').hasMatch(title)
      ? '\u200E$title'
      : title;
}

/// The route a parcel header names: the funded route when present, else the
/// server's city labels. Airports show the city they serve.
(String?, String?) dealRouteLabels(Deal deal) {
  String label(DealRouteEndpoint? endpoint) {
    if (endpoint == null) return '';
    if (endpoint.isAirport && (endpoint.parentName ?? '').isNotEmpty) {
      return endpoint.parentName!;
    }
    return endpoint.displayLabel.isNotEmpty
        ? endpoint.displayLabel
        : endpoint.name;
  }

  final legs = (deal.route?.legs.isNotEmpty ?? false)
      ? deal.route!.legs
      : deal.legs;
  String? from;
  String? to;
  if (legs != null && legs.isNotEmpty) {
    from = label(legs.first.origin);
    to = label(legs.last.destination);
  }
  if ((from ?? '').trim().isEmpty) from = deal.pickupCity;
  if ((to ?? '').trim().isEmpty) to = deal.deliveryCity;
  return (from, to);
}

/// The departure and arrival times of a deal's carrying legs, on their
/// cities' clocks. Null when the payload carries no legs or hours.
String? dealLegTimeLabel(BuildContext context, Deal deal) {
  final legs = (deal.route?.legs.isNotEmpty ?? false)
      ? deal.route!.legs
      : deal.legs;
  if (legs == null || legs.isEmpty) return null;
  final first = legs.first;
  final last = legs.last;
  final depart = first.departAt;
  final arrive = last.arriveAt;
  if (depart == null && arrive == null) return null;
  final locale = Localizations.localeOf(context);
  final fromZone = first.origin?.timeZone;
  final toZone = last.destination?.timeZone;
  if (depart != null && arrive != null) {
    final dayFrom = LocaleFormats.dayMonth(locale, depart, zone: fromZone);
    final dayTo = LocaleFormats.dayMonth(locale, arrive, zone: toZone);
    final timeFrom = LocaleFormats.time(locale, depart, zone: fromZone);
    final timeTo = LocaleFormats.time(locale, arrive, zone: toZone);
    final l = L.of(context);
    return dayFrom == dayTo
        ? '$dayFrom, ${l.tripHours(timeFrom, timeTo)}'
        : l.tripHours(
            LocaleFormats.dateTime(locale, depart, zone: fromZone),
            LocaleFormats.dateTime(locale, arrive, zone: toZone),
          );
  }
  final single = depart ?? arrive!;
  final zone = depart != null ? fromZone : toZone;
  return LocaleFormats.dateTime(locale, single, zone: zone);
}

/// The category's icon, so a list of parcels is scannable without photos.
IconData itemCategoryIcon(ItemCategory category) => switch (category) {
  ItemCategory.documents => Icons.description_outlined,
  ItemCategory.smallBox => Icons.inventory_2_outlined,
  ItemCategory.electronics => Icons.devices_other_outlined,
  ItemCategory.clothing => Icons.checkroom_outlined,
  ItemCategory.medicine => Icons.medication_outlined,
  ItemCategory.food => Icons.restaurant_outlined,
  ItemCategory.beautyCare => Icons.spa_outlined,
  ItemCategory.other || ItemCategory.unknown => Icons.local_shipping_outlined,
};
