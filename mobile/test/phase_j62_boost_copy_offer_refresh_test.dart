/// Phase J6.2: one name for the Boost fee, and an open offer that keeps up.
///
/// **Terminology.** Under J2 the Traveler receives the whole Boost and Wassla
/// charges the sender a separate fee on it. "Wassla boost share" described the
/// retired split model, where Wassla kept part of the Boost. Every screen that
/// names that fee now calls it the Boost fee, in all three languages.
///
/// **Live refresh.** The sender can change their Boost while an offer is
/// pending, which moves the offer's provisional totals. The server now sends
/// `offer.economics_changed` — identifiers only — and the open offer re-reads
/// itself over HTTP. It never adjusts a figure locally, only a pending offer
/// listens, one signal costs one read, and the acceptance refusal from J6.1 is
/// still what makes a stale figure harmless.
library;

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:shiptrip/app/app_state.dart';
import 'package:shiptrip/app/router.dart';
import 'package:shiptrip/core/live/live_updates.dart';
import 'package:shiptrip/core/money/money.dart';
import 'package:shiptrip/core/session/session.dart';
import 'package:shiptrip/design/components/money.dart';
import 'package:shiptrip/design/components/primitives.dart';
import 'package:shiptrip/domain/notification.dart';
import 'package:shiptrip/features/deals/deal_details_screen.dart';
import 'package:shiptrip/features/deals/payment_screen.dart';
import 'package:shiptrip/features/offers/negotiation_screen.dart';
import 'package:shiptrip/features/requests/boost_screen.dart';
import 'package:shiptrip/l10n/app_localizations.dart';
import 'package:shiptrip/features/common/parcel_photo.dart';
import 'package:shiptrip/features/offers/offer_deadline.dart';

import 'phase_j6_ux_acceptance_test.dart' show j6BoostBackend;
import 'support/fake_api.dart';
import 'support/harness.dart';

const _viewerId = 42;
const _otherPartyId = 99;
const _matchId = 77;
const _en = Locale('en');

String _eur(int cents) => Money.eurCents(cents).format(_en);

/// A pending V1 offer as the server publishes it to one side: sender sees only
/// sender totals; traveler sees only traveler reward and Boost bonus.
Map<String, dynamic> _offer({
  int boost = 500,
  String status = 'pending',
  String boostTermsStatus = 'provisional',
  bool viewerIsSender = false,
  List<String> allowedActions = const ['accept', 'decline'],
}) {
  final available = boostTermsStatus != 'unavailable';
  return {
    'id': 1,
    'match': _matchId,
    'parent_offer': null,
    'proposed_by': 'sender',
    'proposer_id': viewerIsSender ? _viewerId : _otherPartyId,
    'economics_version': 'v1_eur',
    'currency': 'EUR',
    'boost_terms_status': boostTermsStatus,
    if (viewerIsSender) ...{
      'sender_total_minor': 3750,
      'sender_total_with_boost_minor': available ? 3750 + boost : null,
    } else ...{
      'traveler_reward_minor': 3000,
      'boost_amount_minor': available ? boost : null,
      'boost_traveler_bonus_minor': available ? boost : null,
      'traveler_total_minor': available ? 3000 + boost : null,
    },
    'status': status,
    'note': '',
    'awaiting_party': status == 'pending' ? 'traveler' : null,
    'awaiting_user_id': status == 'pending'
        ? (viewerIsSender ? _otherPartyId : _viewerId)
        : null,
    'allowed_actions': allowedActions,
  };
}

Map<String, dynamic> _match(
  Map<String, dynamic> latestOffer, {
  bool viewerIsSender = false,
  String status = 'pending',
}) => {
  'id': _matchId,
  'parcel_id': 12,
  'journey_id': 21,
  'start_leg_id': 31,
  'end_leg_id': 32,
  'sender_id': viewerIsSender ? _viewerId : _otherPartyId,
  'traveler_id': viewerIsSender ? _otherPartyId : _viewerId,
  'sender_name': viewerIsSender ? 'Amina' : 'Karim',
  'traveler_name': viewerIsSender ? 'Karim' : 'Amina',
  'status': status,
  'latest_offer': latestOffer,
  'parcel': {
    'id': 12,
    'kind': 'delivery',
    'actual_weight_kg': '2.50',
    'origin': {'id': 1, 'city': 'Paris', 'country_code': 'FR'},
    'destination': {'id': 2, 'city': 'Alger', 'country_code': 'DZ'},
  },
};

/// The server's current negotiation, mutable so a test can play the sender.
class _Negotiation {
  _Negotiation({this.viewerIsSender = false});

  final bool viewerIsSender;
  int boost = 500;
  String status = 'pending';
  String boostTermsStatus = 'provisional';
  String matchStatus = 'pending';
  int? seenTotal;

  Map<String, dynamic> offer() => {
    ..._offer(
      boost: boost,
      status: status,
      boostTermsStatus: boostTermsStatus,
      viewerIsSender: viewerIsSender,
      allowedActions: status == 'pending'
          ? (viewerIsSender ? const ['withdraw'] : const ['accept', 'decline'])
          : const [],
    ),
    'traveler_seen_total_minor': seenTotal,
  };

  FakeBackend backend() => FakeBackend()
    ..on('GET', '/api/me', FakeResponse(200, meFixture()))
    ..handle(
      'GET',
      '/api/matches/$_matchId',
      (_) => FakeResponse(
        200,
        _match(offer(), viewerIsSender: viewerIsSender, status: matchStatus),
      ),
    )
    ..handle(
      'GET',
      '/api/matches/$_matchId/offers',
      (_) => FakeResponse(200, [offer()]),
    );
}

class _LoweredBoost extends _Negotiation {
  _LoweredBoost() {
    seenTotal = 3800;
  }

  @override
  Map<String, dynamic> offer() {
    final current = super.offer();
    final agreed = seenTotal ?? 3800;
    final lowered = agreed > (current['traveler_total_minor'] as int);
    return current..addAll({
      'traveler_seen_total_minor': agreed,
      'allowed_actions': lowered
          ? const ['confirm_total', 'decline']
          : const ['accept', 'decline'],
    });
  }
}

typedef _Screen = ({FakeBackend backend, ProviderContainer container, L l});

Future<_Screen> _open(
  WidgetTester tester,
  _Negotiation negotiation, {
  Locale locale = _en,
  DeviceProfile device = DeviceProfile.android,
  bool routed = false,
  List<RouteBase> extraRoutes = const [],
}) async {
  final backend = negotiation.backend();
  final container = containerFor(backend);
  await pumpApp(
    tester,
    const NegotiationScreen(matchId: _matchId),
    container: container,
    locale: locale,
    device: device,
    routed: routed,
    extraRoutes: extraRoutes,
  );
  await tester.pumpAndSettle();
  container.read(liveUpdatesProvider).bindAccount(_viewerId);
  return (
    backend: backend,
    container: container,
    l: L.of(tester.element(find.byType(NegotiationScreen))),
  );
}

Map<String, dynamic> _signal(String eventId, {int matchId = _matchId}) => {
  'type': 'offer.economics_changed',
  'event_id': eventId,
  'payload': {'match_id': matchId, 'offer_id': 1},
};

Future<void> _deliver(
  WidgetTester tester,
  ProviderContainer container,
  Iterable<Map<String, dynamic>> events, {
  LiveEventSource source = LiveEventSource.websocket,
}) async {
  final live = container.read(liveUpdatesProvider);
  for (final event in events) {
    live.ingest(event, source: source);
  }
  // Past the coalescing window, then let the re-read land.
  await tester.pump(const Duration(milliseconds: 100));
  await tester.pumpAndSettle();
}

int _detailReads(FakeBackend backend) =>
    backend.to('GET', '/api/matches/$_matchId').length;

Money _hero(WidgetTester tester) =>
    tester.widget<OfferFigure>(find.byType(OfferFigure)).amount;

Map<String, dynamic> _senderDeal() => {
  'id': 7,
  'accepted_offer_id': 8,
  'delivery_request_id': 12,
  'journey_id': 21,
  'sender_id': _viewerId,
  'traveler_id': _otherPartyId,
  'status': 'payment_required',
  'is_legacy': false,
  'terms': {
    'currency': 'EUR',
    'sender_total_minor': 3750,
    'sender_total_with_boost_minor': 4550,
    'is_legacy': false,
  },
  'leg_allocations': <Object>[],
  'cancellation': {
    'allowed': false,
    'mode': '',
    'refusal_code': 'deal_not_cancellable',
  },
};

void main() {
  group('a lowered Boost on the traveler’s own counter', () {
    const phone = DeviceProfile(name: '360 px', size: Size(360, 800));

    test(
      'the reminder opens the negotiation without a price in the payload',
      () {
        final row = AppNotification.fromJson({
          'id': 5,
          'channel': 'offer.updated',
          'event_id': 'changed-total',
          'payload': {
            'kind': 'offer_total_changed',
            'match_id': _matchId,
            'offer_id': 1,
          },
        });
        expect((row.destination! as OpenMatch).matchId, _matchId);
      },
    );

    for (final code in ['en', 'fr', 'ar']) {
      testWidgets('confirm the exact server total in $code', (tester) async {
        final negotiation = _LoweredBoost();
        final locale = Locale(code);
        final screen = await _open(
          tester,
          negotiation,
          locale: locale,
          device: phone,
        );
        final l = screen.l;
        final shown = Money.eurCents(3500).format(locale);
        final acceptLabel = l.offerYes;
        expect(find.text(l.offerLoweredBoost(shown)), findsOneWidget);
        expect(find.text(acceptLabel), findsNothing);
        const path = '/api/offers/1/confirm-total';
        screen.backend.handle('POST', path, (request) {
          expect(request.body, {'traveler_total_minor': 3500});
          negotiation.seenTotal = 3500;
          return FakeResponse(200, negotiation.offer());
        });
        await tester.tap(find.widgetWithText(AppButton, l.actionConfirm));
        await tester.pumpAndSettle();
        expect(screen.backend.to('POST', path), hasLength(1));
        expect(find.text(l.actionConfirm), findsNothing);
        expect(find.widgetWithText(AppButton, acceptLabel), findsOneWidget);
        expect(find.widgetWithText(AppButton, l.offerNo), findsOneWidget);
        expect(find.text(l.offerWithdraw), findsNothing);
      });
    }

    testWidgets('a stale confirmation never confirms a second cut', (
      tester,
    ) async {
      final negotiation = _LoweredBoost();
      final screen = await _open(tester, negotiation, device: phone);
      const path = '/api/offers/1/confirm-total';
      screen.backend.handle('POST', path, (request) {
        expect(request.body, {'traveler_total_minor': 3500});
        negotiation.boost = 0;
        return const FakeResponse(409, {'code': 'offer_economics_changed'});
      });
      await tester.tap(find.widgetWithText(AppButton, screen.l.actionConfirm));
      await tester.pumpAndSettle();
      expect(screen.backend.to('POST', path), hasLength(1));
      expect(find.text(screen.l.offerLoweredBoost(_eur(3000))), findsOneWidget);
      expect(find.text(screen.l.staleOfferEconomicsChanged), findsOneWidget);
    });

    testWidgets('the refusal clears when the confirmation hint arrives', (
      tester,
    ) async {
      final negotiation = _Negotiation();
      final screen = await _open(tester, negotiation, device: phone);
      final l = screen.l;
      const path = '/api/offers/1/accept';
      screen.backend.on(
        'POST',
        path,
        const FakeResponse(409, {'code': 'traveler_confirmation_required'}),
      );
      expect(find.text(l.actionConfirm), findsNothing);
      await tester.tap(find.widgetWithText(AppButton, l.offerYes));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(TextButton, l.offerAccept));
      await tester.pumpAndSettle();
      expect(find.text(l.offerTravelerMustConfirm), findsOneWidget);
      final accept = find.widgetWithText(AppButton, l.offerYes);
      expect(tester.widget<AppButton>(accept).onPressed, isNull);
      negotiation.seenTotal = 3500;
      await _deliver(tester, screen.container, [_signal('confirmed')]);
      expect(find.text(l.offerTravelerMustConfirm), findsNothing);
      expect(tester.widget<AppButton>(accept).onPressed, isNotNull);
      expect(screen.backend.to('POST', path), hasLength(1));
    });
  });

  // -------------------------------------------------------------------------
  // Terminology and party-money visibility
  // -------------------------------------------------------------------------

  group('no screen or catalogue shows a fee, split, or the other side’s pay', () {
    test('in every language, Boost bonus stays named and fees are gone', () {
      final expected = {
        'en': 'Boost bonus',
        'fr': 'Bonus Boost',
        'ar': 'مكافأة التعزيز',
      };
      for (final MapEntry(key: code, value: bonus) in expected.entries) {
        final l = lookupL(Locale(code));
        expect(l.moneyBoostBonus, bonus, reason: code);
      }

      // French keeps one name ("Booster") across the flow.
      final fr = lookupL(const Locale('fr'));
      expect(fr.boostSectionTitle, startsWith('Booster'));
      expect(fr.boostCompatibilityNote, isNot(contains('mise en avant')));

      // Nothing the app can render mentions a Wassla fee, a Boost fee or the
      // retired share phrase: not in a translation, and not in a screen.
      final forbidden = RegExp(
        r'boost share|wassla fee|boost fee|frais wassla|frais boost|Part de Wassla sur la mise en avant|رسوم Wassla|رسوم التعزيز|حصة Wassla من التعزيز',
        caseSensitive: false,
      );
      final offenders = <String>[
        for (final entity in Directory('lib').listSync(recursive: true))
          if (entity is File &&
              (entity.path.endsWith('.arb') || entity.path.endsWith('.dart')) &&
              forbidden.hasMatch(entity.readAsStringSync()))
            entity.path,
      ];
      expect(offenders, isEmpty);
    });

    testWidgets('the Sender offer shows one total and no fee or reward', (
      tester,
    ) async {
      final screen = await _open(tester, _Negotiation(viewerIsSender: true));
      final l = screen.l;

      await tester.tap(find.text(l.requestDetails));
      await tester.pumpAndSettle();
      final labels = tester
          .widget<MoneyBreakdown>(find.byType(MoneyBreakdown))
          .lines
          .map((line) => line.label)
          .toList();
      expect(labels, [l.offerYouPaid]);
      expect(find.textContaining(_eur(4250)), findsWidgets);
      expect(find.text('Wassla boost share'), findsNothing);
      expect(find.text('Boost fee'), findsNothing);
      expect(find.text('Wassla fee'), findsNothing);
      expect(find.text('Traveler receives'), findsNothing);
      expect(find.textContaining(_eur(3000)), findsNothing);
      expect(find.textContaining(_eur(3500)), findsNothing);
    });

    testWidgets('the Sender Deal shows one total and no fee or reward', (
      tester,
    ) async {
      final backend = FakeBackend()
        ..on('GET', '/api/me', FakeResponse(200, meFixture()))
        ..on('GET', '/api/deals/7', FakeResponse(200, _senderDeal()));
      await pumpApp(
        tester,
        const DealDetailsScreen(dealId: 7),
        container: containerFor(backend),
      );
      await tester.pumpAndSettle();
      final l = L.of(tester.element(find.byType(DealDetailsScreen)));
      final moneyHeader = find.text(l.dealMoneySection);
      await tester.scrollUntilVisible(
        moneyHeader,
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(moneyHeader);
      await tester.pumpAndSettle();

      expect(find.text(l.moneyYouPay), findsOneWidget);
      expect(find.textContaining(_eur(4550)), findsWidgets);
      expect(find.text('Wassla boost share'), findsNothing);
      expect(find.text('Boost fee'), findsNothing);
      expect(find.text('Wassla fee'), findsNothing);
      expect(find.text('Traveler receives'), findsNothing);
      expect(find.textContaining(_eur(3000)), findsNothing);
      expect(find.textContaining(_eur(3800)), findsNothing);
    });

    testWidgets('the Sender payment shows sender totals and no fee or bonus', (
      tester,
    ) async {
      final backend = FakeBackend()
        ..on('GET', '/api/me', FakeResponse(200, meFixture()))
        ..on('GET', '/api/deals/7', FakeResponse(200, _senderDeal()))
        ..on(
          'GET',
          '/api/payments/providers',
          const FakeResponse(200, {
            'timing_mode': 'after_acceptance',
            'canonical_currency': 'EUR',
            'providers': <Object>[],
          }),
        )
        ..on(
          'GET',
          '/api/deals/7/payment',
          const FakeResponse(200, {
            'deal_id': 7,
            'deal_status': 'payment_required',
            'currency': 'EUR',
            'sender_total_with_boost_eur_cents': 4550,
            'order': {
              'public_reference': 'ord_7',
              'purpose': 'deal_balance',
              'status': 'required',
              'currency': 'EUR',
              'amount_eur_cents': 4550,
              'outstanding_eur_cents': 4550,
              'paid_eur_cents': 0,
              'attempts': <Object>[],
              'refunds': <Object>[],
              'providers': <Object>[],
            },
          }),
        );
      await pumpApp(
        tester,
        const DealPaymentScreen(dealId: 7),
        container: containerFor(backend),
      );
      await tester.pumpAndSettle();
      final l = L.of(tester.element(find.byType(DealPaymentScreen)));

      await tester.tap(find.text(l.requestDetails));
      await tester.pumpAndSettle();
      expect(find.text(l.moneyTotal), findsOneWidget);
      expect(find.textContaining(_eur(4550)), findsWidgets);
      expect(find.text('Wassla boost share'), findsNothing);
      expect(find.text('Boost fee'), findsNothing);
      expect(find.text('Wassla fee'), findsNothing);
      expect(find.text(l.moneyBoostBonus), findsNothing);
      expect(find.textContaining(_eur(3000)), findsNothing);
      expect(find.textContaining(_eur(3800)), findsNothing);
    });

    testWidgets('the Boost screen shows only what the sender paid, no fee', (
      tester,
    ) async {
      await pumpApp(
        tester,
        const BoostScreen(requestId: 42),
        container: containerFor(j6BoostBackend()),
      );
      await tester.pumpAndSettle();
      final l = L.of(tester.element(find.byType(BoostScreen)));
      await tester.scrollUntilVisible(
        find.text(l.boostHistoryTitle),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(find.text(l.boostHistoryTitle));
      await tester.pumpAndSettle();

      expect(find.text(l.boostYourCostLabel), findsOneWidget);
      expect(find.text('€5'), findsWidgets);
      expect(find.text('Boost fee'), findsNothing);
      expect(find.text('Wassla fee'), findsNothing);
      expect(find.text('€1.25'), findsNothing);
    });

    testWidgets('a traveler says yes to days and a photo, not only cities', (
      tester,
    ) async {
      final negotiation = _Negotiation();
      final match = _match(negotiation.offer());
      match['parcel'] = {
        ...(match['parcel'] as Map<String, Object>),
        'ready_window_start': '2026-12-21T07:00:00Z',
        'ready_window_end': '2026-12-21T19:00:00Z',
        'deadline_at': '2026-12-24T17:00:00Z',
        'item_photo_media_id': 5,
      };
      final backend = negotiation.backend()
        ..on('GET', '/api/matches/$_matchId', FakeResponse(200, match));
      await pumpApp(
        tester,
        const NegotiationScreen(matchId: _matchId),
        container: containerFor(backend),
        locale: _en,
      );
      await tester.pumpAndSettle();
      expect(find.textContaining('Collect Dec 21'), findsOneWidget);
      expect(find.textContaining('Deliver by Dec 24'), findsOneWidget);
      expect(find.byType(ParcelPhotoHead), findsOneWidget);
      expect(find.byType(OfferDeadline), findsOneWidget);
      expect(backend.to('GET', '/api/parcels/12'), isEmpty);
    });

    for (final (locale, forbiddenFee) in [
      (const Locale('fr'), 'Frais Boost'),
      (const Locale('ar'), 'رسوم التعزيز'),
    ]) {
      testWidgets(
        'the Sender total fits a small phone without fees in ${locale.languageCode}',
        (tester) async {
          final screen = await _open(
            tester,
            _Negotiation(viewerIsSender: true),
            locale: locale,
            device: DeviceProfile.smallAndroid,
          );
          await tester.scrollUntilVisible(
            find.text(screen.l.requestDetails),
            120,
            scrollable: find.byType(Scrollable).first,
          );
          await tester.ensureVisible(find.text(screen.l.requestDetails));
          await tester.pumpAndSettle();
          await tester.tap(find.text(screen.l.requestDetails));
          await tester.pumpAndSettle();
          await tester.scrollUntilVisible(
            find.text(screen.l.offerYouPaid),
            120,
            scrollable: find.byType(Scrollable).first,
          );
          expect(find.text(screen.l.offerYouPaid), findsOneWidget);
          expect(find.textContaining(forbiddenFee), findsNothing);
          expect(tester.takeException(), isNull);
          expect(
            Directionality.of(tester.element(find.byType(NegotiationScreen))),
            locale.languageCode == 'ar' ? TextDirection.rtl : TextDirection.ltr,
          );
        },
      );
    }
  });

  // -------------------------------------------------------------------------
  // The signal's reach
  // -------------------------------------------------------------------------

  group('the signal reaches only what shows offer money', () {
    test('an open offer and the Open offers list; not the bell', () {
      expect(
        resourcesForLiveEvent('offer.economics_changed', {
          'match_id': _matchId,
          'offer_id': 1,
        }),
        {
          const LiveResource.matches(),
          const LiveResource.offerEconomics(_matchId),
        },
      );
      // Malformed identity: still no detail read, still nothing else.
      expect(
        resourcesForLiveEvent('offer.economics_changed', {'match_id': 'x'}),
        {const LiveResource.matches()},
      );
      // A lifecycle event never pokes the Boost-only subscription.
      expect(
        resourcesForLiveEvent('offer.updated', {'match_id': _matchId}),
        isNot(contains(const LiveResource.offerEconomics(_matchId))),
      );
    });

    test('its inbox row opens the negotiation', () {
      final row = AppNotification.fromJson({
        'id': 5,
        'channel': 'offer.economics_changed',
        'event_id': 'e1',
        'payload': {'match_id': _matchId, 'offer_id': 1},
        'read_at': null,
        'created_at': '2026-09-16T10:00:00Z',
      });
      expect(row.channel, NotificationChannel.offerEconomicsChanged);
      expect(row.destination, isA<OpenMatch>());
      expect((row.destination! as OpenMatch).matchId, _matchId);
    });

    test('the Open offers list re-reads once; the badge does not', () async {
      var matchesReads = 0;
      var unreadReads = 0;
      final backend = FakeBackend()
        ..on('GET', '/api/me', FakeResponse(200, meFixture()))
        ..handle('GET', '/api/matches', (_) {
          matchesReads++;
          return FakeResponse(200, [_match(_offer())]);
        })
        ..handle('GET', '/api/notifications/unread-count', (_) {
          unreadReads++;
          return const FakeResponse(200, {
            'unread': 0,
            'active': 0,
            'unread_active': 0,
          });
        });
      final container = containerFor(backend);
      addTearDown(container.dispose);
      // Measure live-event reads after sign-in finishes. A 20 ms sleep could
      // count the null -> signed-in provider rebuild as another event read on
      // a busy runner, even though it belongs to session restoration.
      await launch(container);
      expect(container.read(accountProvider)?.id, _viewerId);
      final lists = container.listen(matchesProvider, (_, _) {});
      final badge = container.listen(unreadNotificationsProvider, (_, _) {});
      addTearDown(lists.close);
      addTearDown(badge.close);
      for (var i = 0; i < 50 && matchesReads + unreadReads < 2; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 10));
      }
      await Future<void>.delayed(const Duration(milliseconds: 20));
      final (listBefore, badgeBefore) = (matchesReads, unreadReads);

      container.read(liveUpdatesProvider)
        ..bindAccount(_viewerId)
        ..ingest(_signal('list-1'), source: LiveEventSource.websocket);
      for (var i = 0; i < 50 && matchesReads == listBefore; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 10));
      }
      await Future<void>.delayed(const Duration(milliseconds: 150));

      expect(matchesReads, listBefore + 1);
      expect(unreadReads, badgeBefore);
    });
  });

  // -------------------------------------------------------------------------
  // The Traveler's open offer
  // -------------------------------------------------------------------------

  group('an open pending offer follows the sender\'s Boost', () {
    testWidgets('a raised Boost re-reads the offer and says so, once', (
      tester,
    ) async {
      final negotiation = _Negotiation();
      final screen = await _open(tester, negotiation);
      final l = screen.l;
      expect(_hero(tester), Money.eurCents(3500));
      // Nothing changed yet, so nothing says it did.
      expect(find.text(l.offerEconomicsUpdated), findsNothing);
      final detailBefore = _detailReads(screen.backend);
      final historyBefore = screen.backend
          .to('GET', '/api/matches/$_matchId/offers')
          .length;

      negotiation.boost = 800;
      await _deliver(tester, screen.container, [_signal('raise')]);

      expect(_hero(tester), Money.eurCents(3800));
      expect(find.textContaining(_eur(800)), findsWidgets);
      expect(
        find.text(l.offerBoostIncludedTraveler(_eur(800))),
        findsOneWidget,
      );
      expect(find.text(l.offerEconomicsUpdated), findsOneWidget);
      // One signal, one read of the offer. The history list is not re-read:
      // past offers publish no total, so a Boost cannot change them.
      expect(_detailReads(screen.backend), detailBefore + 1);
      expect(
        screen.backend.to('GET', '/api/matches/$_matchId/offers').length,
        historyBefore,
      );
    });

    testWidgets('a lowered Boost re-reads the offer too', (tester) async {
      final negotiation = _Negotiation()..boost = 800;
      final screen = await _open(tester, negotiation);
      expect(_hero(tester), Money.eurCents(3800));

      negotiation.boost = 300;
      await _deliver(tester, screen.container, [_signal('lower')]);

      expect(_hero(tester), Money.eurCents(3300));
      expect(find.text(screen.l.offerEconomicsUpdated), findsOneWidget);
    });

    testWidgets('a removed Boost takes its row and note with it', (
      tester,
    ) async {
      final negotiation = _Negotiation();
      final screen = await _open(tester, negotiation);
      final l = screen.l;
      expect(find.text(l.moneyBoostBonus), findsOneWidget);

      negotiation.boost = 0;
      await _deliver(tester, screen.container, [_signal('remove')]);

      expect(_hero(tester), Money.eurCents(3000));
      expect(find.text(l.moneyBoostBonus), findsNothing);
      expect(find.text(l.moneyBaseReward), findsNothing);
      expect(find.text(l.offerBoostIncludedTraveler(_eur(500))), findsNothing);
      expect(find.text(l.offerEconomicsUpdated), findsOneWidget);
    });

    testWidgets('the Sender sees the same re-read with their own total', (
      tester,
    ) async {
      final negotiation = _Negotiation(viewerIsSender: true);
      final screen = await _open(tester, negotiation);

      negotiation.boost = 800;
      await _deliver(tester, screen.container, [_signal('sender')]);

      // €37.50 + €8 Boost = €45.50, as the server published it.
      expect(find.text(screen.l.offerEconomicsUpdated), findsOneWidget);
      await tester.scrollUntilVisible(
        find.text(screen.l.requestDetails),
        120,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(find.text(screen.l.requestDetails));
      await tester.pumpAndSettle();
      expect(find.textContaining(_eur(4550)), findsWidgets);
      expect(find.text('Boost fee'), findsNothing);
      expect(find.text('Wassla fee'), findsNothing);
    });

    testWidgets('a re-read that changes nothing says nothing', (tester) async {
      final screen = await _open(tester, _Negotiation());
      await _deliver(tester, screen.container, [_signal('same')]);
      expect(_hero(tester), Money.eurCents(3500));
      expect(find.text(screen.l.offerEconomicsUpdated), findsNothing);
    });

    testWidgets('a burst and its duplicates cost one read', (tester) async {
      final negotiation = _Negotiation();
      final screen = await _open(tester, negotiation);
      final before = _detailReads(screen.backend);

      negotiation.boost = 900;
      final live = screen.container.read(liveUpdatesProvider);
      // The same event over the socket and a push copy, plus quick edits.
      live.ingest(_signal('burst-1'), source: LiveEventSource.firebase);
      await _deliver(tester, screen.container, [
        _signal('burst-1'),
        _signal('burst-2'),
        _signal('burst-3'),
      ]);

      expect(_detailReads(screen.backend), before + 1);
      expect(_hero(tester), Money.eurCents(3900));

      // A replay of an event already handled is not a second read.
      await _deliver(tester, screen.container, [_signal('burst-2')]);
      expect(_detailReads(screen.backend), before + 1);
    });

    testWidgets('someone else\'s signal and other events leave it alone', (
      tester,
    ) async {
      final negotiation = _Negotiation();
      final screen = await _open(tester, negotiation);
      final before = _detailReads(screen.backend);
      final historyBefore = screen.backend
          .to('GET', '/api/matches/$_matchId/offers')
          .length;

      negotiation.boost = 800;
      await _deliver(tester, screen.container, [
        _signal('other-match', matchId: 78),
        {
          'type': 'chat.message.new',
          'event_id': 'chat-1',
          'payload': {'match_id': _matchId},
        },
        {
          'type': 'deal.updated',
          'event_id': 'deal-1',
          'payload': {'deal_id': 5},
        },
        {
          'type': 'ping',
          'payload': {'match_id': _matchId},
        },
      ]);

      expect(_detailReads(screen.backend), before);
      expect(
        screen.backend.to('GET', '/api/matches/$_matchId/offers').length,
        historyBefore,
      );
      expect(_hero(tester), Money.eurCents(3500));
    });
  });

  // -------------------------------------------------------------------------
  // Closed offers
  // -------------------------------------------------------------------------

  group('a closed offer does not listen', () {
    testWidgets('an accepted offer ignores the signal entirely', (
      tester,
    ) async {
      final negotiation = _Negotiation()
        ..status = 'accepted'
        ..boostTermsStatus = 'frozen'
        ..matchStatus = 'accepted';
      final screen = await _open(tester, negotiation);
      final before = _detailReads(screen.backend);

      negotiation.boost = 800;
      await _deliver(tester, screen.container, [_signal('frozen')]);

      expect(_detailReads(screen.backend), before);
      await tester.tap(find.text(screen.l.requestDetails));
      await tester.pumpAndSettle();
      expect(find.text(_eur(3500)), findsOneWidget);
    });

    testWidgets('an offer that closes while open stops listening', (
      tester,
    ) async {
      final negotiation = _Negotiation();
      final screen = await _open(tester, negotiation);

      // The sender declined: the lifecycle event re-reads the match as usual.
      negotiation
        ..status = 'declined'
        ..boostTermsStatus = 'unavailable';
      await _deliver(tester, screen.container, [
        {
          'type': 'offer.updated',
          'event_id': 'declined',
          'payload': {'match_id': _matchId},
        },
      ]);
      final before = _detailReads(screen.backend);

      await _deliver(tester, screen.container, [_signal('after-close')]);
      expect(_detailReads(screen.backend), before);
    });
  });

  // -------------------------------------------------------------------------
  // The acceptance guard is still the guarantee
  // -------------------------------------------------------------------------

  group('accepting across a Boost change', () {
    testWidgets(
      'a stale confirm is refused, and the new figures are what gets accepted',
      (tester) async {
        final negotiation = _Negotiation();
        final screen = await _open(
          tester,
          negotiation,
          routed: true,
          extraRoutes: [
            GoRoute(
              path: '/deals/:id',
              name: Routes.deal,
              builder: (_, state) => Text('deal ${state.pathParameters['id']}'),
            ),
          ],
        );
        final l = screen.l;
        final bodies = <Object?>[];
        screen.backend.handle('POST', '/api/offers/1/accept', (request) {
          bodies.add(request.body);
          final body = request.body as Map;
          final current = negotiation.offer();
          if (body['traveler_total_minor'] != current['traveler_total_minor']) {
            return FakeResponse(409, {
              'code': 'offer_economics_changed',
              'detail': 'This offer\'s amounts changed.',
              'current_economics': {
                'traveler_total_minor': current['traveler_total_minor'],
              },
            });
          }
          return FakeResponse(201, _senderDeal());
        });

        // The Traveler opens the confirmation at €35...
        await tester.tap(find.widgetWithText(AppButton, l.offerYes));
        await tester.pumpAndSettle();
        expect(
          find.text(l.offerAcceptTravelerConfirmTitle(_eur(3500))),
          findsOneWidget,
        );
        // ...the sender raises the Boost before the signal arrives...
        negotiation.boost = 800;
        await tester.tap(find.widgetWithText(TextButton, l.offerAccept));
        await tester.pumpAndSettle();

        // ...and the server, not the socket, is what stops a €35 Deal.
        expect(bodies, [
          {'traveler_total_minor': 3500},
        ]);
        expect(find.text(l.staleOfferEconomicsChanged), findsOneWidget);
        expect(_hero(tester), Money.eurCents(3800));

        // The signal lands late. Harmless: the screen already re-read.
        await _deliver(tester, screen.container, [_signal('late')]);
        expect(_hero(tester), Money.eurCents(3800));
        // Let the failure snackbar go so the footer button is reachable.
        await tester.pump(const Duration(seconds: 5));
        await tester.pumpAndSettle();

        // Accepting now is an explicit choice of the new figures.
        await tester.tap(find.widgetWithText(AppButton, l.offerYes));
        await tester.pumpAndSettle();
        expect(
          find.text(l.offerAcceptTravelerConfirmTitle(_eur(3800))),
          findsOneWidget,
        );
        await tester.tap(find.widgetWithText(TextButton, l.offerAccept));
        await tester.pumpAndSettle();
        expect(bodies.last, {'traveler_total_minor': 3800});
        expect(bodies, hasLength(2));
        // Accepted: the Traveler lands on the Deal the server created.
        expect(find.text('deal 7'), findsOneWidget);
      },
    );

    testWidgets('the update line reads right-to-left in Arabic', (
      tester,
    ) async {
      final negotiation = _Negotiation();
      final screen = await _open(
        tester,
        negotiation,
        locale: const Locale('ar'),
        device: DeviceProfile.smallAndroid,
      );

      negotiation.boost = 800;
      await _deliver(tester, screen.container, [_signal('ar')]);

      final notice = find.widgetWithText(
        InfoNotice,
        screen.l.offerEconomicsUpdated,
      );
      expect(notice, findsOneWidget);
      expect(
        screen.l.offerEconomicsUpdated,
        'تم تحديث العرض. هذه أحدث المبالغ.',
      );
      expect(Directionality.of(tester.element(notice)), TextDirection.rtl);
      expect(tester.takeException(), isNull);
    });
  });
}
