/// UX redesign phase 4, part B: profile hub, earnings, public profile, reviews.
///
/// Every screen reads the server: the overview's rating and completed count,
/// the per-currency earnings buckets, the public profile allowlist and the
/// review form's tags. Nothing in these tests invents a number.
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shiptrip/app/router.dart';
import 'package:shiptrip/core/money/money.dart';
import 'package:shiptrip/core/session/session.dart';
import 'package:shiptrip/design/components/money.dart';
import 'package:shiptrip/design/components/primitives.dart';
import 'package:shiptrip/domain/deal.dart';
import 'package:shiptrip/domain/payout.dart';
import 'package:shiptrip/features/deals/rate_screen.dart';
import 'package:shiptrip/features/discovery/person_screen.dart';
import 'package:shiptrip/features/discovery/public_profile_screen.dart';
import 'package:shiptrip/features/profile/payouts_screen.dart';
import 'package:shiptrip/features/profile/profile_screen.dart';
import 'package:shiptrip/l10n/app_localizations.dart';

import 'support/discovery_harness.dart';
import 'support/fake_api.dart';
import 'support/harness.dart';
import 'support/ux_matrix.dart';
import 'support/ux_screenshots.dart';

const _phone = DeviceProfile(name: '360x760', size: Size(360, 760));
const _rtlPhone = DeviceProfile(
  name: '360x760 @1.3',
  size: Size(360, 760),
  textScale: 1.3,
);
const _tall = DeviceProfile(name: 'tall (412x2400)', size: Size(412, 2400));

L _l(Locale locale) => lookupL(locale);

Map<String, dynamic> _me({
  String name = 'Amina Bouzid',
  bool kyc = true,
  String? kycStatus,
  String? rejection,
  bool email = true,
}) => {
  ...meFixture(),
  'full_name': name,
  'is_kyc_verified': kyc,
  'kyc_status': kycStatus ?? (kyc ? 'verified' : 'unverified'),
  'kyc_rejection_reason': rejection,
  'is_email_verified': email,
};

FakeBackend _memberBackend({
  Map<String, dynamic>? me,
  int completed = 0,
  Map<String, dynamic>? ratingSummary,
  String? supportEmail,
  List<Map<String, dynamic>> deals = const [],
  List<Map<String, dynamic>>? payouts,
}) {
  final backend = discoveryBackend()
    ..on('GET', '/api/me', FakeResponse(200, me ?? _me()))
    ..handle(
      'GET',
      '/api/deals',
      (r) => r.query['status'] != null
          ? FakeResponse(200, {'count': completed})
          : FakeResponse(200, deals),
    )
    ..on(
      'GET',
      '/api/users/me/ratings/summary',
      FakeResponse(
        200,
        ratingSummary ?? {'state': 'new', 'average': null, 'count': 0},
      ),
    )
    ..on('GET', '/api/support', FakeResponse(200, {'email': supportEmail}));
  if (payouts != null) {
    backend.on(
      'GET',
      '/api/payouts',
      FakeResponse(200, {
        'count': payouts.length,
        'next': null,
        'previous': null,
        'results': payouts,
      }),
    );
  }
  return backend;
}

Map<String, dynamic> _payoutMobileJson({
  required String reference,
  required int dealId,
  required String displayState,
  required int eurCents,
  String? settlement = 'EUR',
  int? dzd,
  String? blockingReason,
}) => {
  'reference': reference,
  'deal_id': dealId,
  'rail': settlement == 'DZD' ? 'manual_dzd' : 'stripe_eur',
  'amount_eur_cents': eurCents,
  'settlement_currency': settlement,
  'dzd_amount': dzd,
  'state': switch (displayState) {
    'needs_attention' => 'blocked',
    'protection_active' => 'scheduled',
    _ => displayState,
  },
  'display_state': displayState,
  'message_key': 'payout.$displayState',
  'protection_active': displayState == 'protection_active',
  'blocking_reason': blockingReason,
  'available_actions': const ['view_payout'],
  'updated_at': '2026-12-01T10:00:00Z',
};

Map<String, dynamic> _payoutItemJson({
  required int id,
  required String reference,
  required int dealId,
  required String displayState,
  required int eurCents,
  String? settlement = 'EUR',
  int? dzd,
  String? tracking,
  String? blockingReason,
}) => {
  'id': id,
  'deal_id': dealId,
  'amount_eur_cents': eurCents,
  'method': settlement == 'DZD' ? 'dzd_manual' : 'stripe',
  'status': switch (displayState) {
    'needs_attention' => 'blocked',
    'protection_active' => 'scheduled',
    _ => displayState,
  },
  'reference': reference,
  'tracking_number': ?tracking,
  'payout_currency': settlement,
  'payout_amount': null,
  'created_at': '2026-12-01T10:00:00Z',
  'paid_at': null,
  'mobile': _payoutMobileJson(
    reference: reference,
    dealId: dealId,
    displayState: displayState,
    eurCents: eurCents,
    settlement: settlement,
    dzd: dzd,
    blockingReason: blockingReason,
  ),
};

Map<String, dynamic> _dealJson({
  required int id,
  required int travelerId,
  int senderId = 7,
  required String activity,
  required int? travelerMinor,
  String status = 'funded',
  String? deliveryConfirmedAt,
}) => {
  'id': id,
  'sender_id': senderId,
  'traveler_id': travelerId,
  'status': status,
  'is_legacy': false,
  'leg_allocations': <Object>[],
  'activity_state': activity,
  'delivery_confirmed_at': ?deliveryConfirmedAt,
  if (travelerMinor != null)
    'terms': {
      'currency': 'EUR',
      'is_legacy': false,
      'traveler_reward_minor': travelerMinor,
      'traveler_total_minor': travelerMinor,
    },
};

Map<String, dynamic> _personProfile({
  String name = 'Samira',
  bool verified = true,
  Object? rating = const {'state': 'rated', 'average': 4.8, 'count': 24},
  int deliveries = 7,
  List<Map<String, dynamic>> routes = const [],
}) => {
  ...profileCardFixture(id: 'p-1', name: name, routes: routes),
  'identity_verified': verified,
  'rating': rating,
  'completed_deliveries': deliveries,
};

Map<String, dynamic> _personPage({
  Map<String, dynamic>? profile,
  List<Map<String, dynamic>> trips = const [],
  List<Map<String, dynamic>> requests = const [],
}) => {
  'state': 'results',
  'profile': profile ?? _personProfile(routes: [usualRouteFixture()]),
  'trips': trips,
  'requests': requests,
};

Map<String, dynamic> _reviewsPage() => {
  'state': 'results',
  'rating': {'state': 'rated', 'average': 4.8, 'count': 24},
  'results': [
    {
      'id': 31,
      'score': 5,
      'tags': ['on_time'],
      'comment': 'Careful and on time',
      'comment_removed': false,
      'written_by': 'sender',
      'month': '2026-11',
      'my_report': null,
    },
  ],
  'next_offset': null,
};

Map<String, dynamic> _dealDetailJson({
  bool submitted = false,
  bool bothSides = false,
}) => {
  'id': 7,
  'sender_id': 42,
  'traveler_id': 99,
  'status': 'completed',
  'is_legacy': false,
  'leg_allocations': <Object>[],
  'ratings': {
    'state': submitted
        ? (bothSides ? 'revealed' : 'submitted_waiting')
        : 'available',
    'deal_id': 7,
    'window_open': true,
    'can_rate': !submitted,
    'submitted': submitted,
    'counterparty_submitted': submitted && bothSides,
    'both_sides_submitted': submitted && bothSides,
    'allowed_tags': ['on_time', 'careful'],
    'max_comment_length': 500,
    'ratings': <Object>[],
  },
};

Map<String, dynamic> _dealRowJson() => {
  'id': 7,
  'sender_id': 42,
  'traveler_id': 99,
  'status': 'completed',
  'is_legacy': false,
  'leg_allocations': <Object>[],
  'activity_state': 'completed',
  'pickup_city': 'Paris',
  'delivery_city': 'Algiers',
  'counterparty': {'id': 99, 'name': 'Karim'},
  'parcel': {'title': 'Winter clothes', 'category': 'clothing', 'weight_kg': 2},
};

FakeBackend _reviewBackend({
  bool submitted = false,
  bool bothSides = false,
  List<RecordedRequest>? posts,
}) {
  final backend = _memberBackend(deals: [_dealRowJson()])
    ..on(
      'GET',
      '/api/deals/7',
      FakeResponse(
        200,
        _dealDetailJson(submitted: submitted, bothSides: bothSides),
      ),
    );
  if (posts != null) {
    backend.handle('POST', '/api/deals/7/ratings', (request) {
      posts.add(request);
      return FakeResponse(201, {
        'id': 1,
        'deal_id': 7,
        'score': request.body['score'],
        'tags': request.body['tags'] ?? const <String>[],
        'comment': request.body['comment'],
      });
    });
  }
  return backend;
}

Future<ProviderContainer> _pumpGuest(
  WidgetTester tester,
  FakeBackend backend,
  Widget screen, {
  DeviceProfile device = _tall,
}) async {
  final container = ProviderContainer(
    retry: (_, _) => null,
    overrides: [
      tokenStoreProvider.overrideWithValue(FakeTokenStore()),
      sessionCoreProvider.overrideWithValue(coreFor(backend, signedIn: false)),
      fakeApiClient(backend),
    ],
  );
  addTearDown(container.dispose);
  await launchPumped(tester, container);
  await pumpApp(
    tester,
    screen,
    container: container,
    device: device,
    routed: true,
    extraRoutes: discoveryMarkers(),
  );
  await tester.pumpAndSettle();
  return container;
}

Finder get _verticalScroll => find.byWidgetPredicate(
  (w) => w is Scrollable && w.axisDirection == AxisDirection.down,
);

void main() {
  loadUxScreenshotFonts();

  group('profile overview', () {
    testWidgets('a new member sees no reviews state, never zero stars', (
      tester,
    ) async {
      final backend = _memberBackend(
        me: _me(
          name: 'Nora Benali',
          kyc: false,
          kycStatus: 'unverified',
          email: false,
        ),
      );
      await pumpDiscovery(
        tester,
        const ProfileScreen(),
        backend,
        device: _phone,
      );
      final l = _l(const Locale('en'));

      expect(find.text('Nora Benali'), findsOneWidget);
      expect(find.text(l.profileNoReviewsYet), findsOneWidget);
      expect(find.textContaining('0.0'), findsNothing);
      expect(
        find.text(l.profileCompletedDeliveries.toUpperCase()),
        findsOneWidget,
      );
      expect(find.text('0'), findsOneWidget);
      expect(find.text(l.kycStatusNotStarted), findsWidgets);
      expect(find.text(l.kycStartAction), findsOneWidget);
      expect(find.text(l.profileVerifyEmail), findsOneWidget);
      expect(find.text(l.profileViewPublicProfile), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets(
      'an established member sees published rating with count and deliveries, '
      'and the public profile link opens',
      (tester) async {
        final backend = _memberBackend(
          me: _me(),
          completed: 12,
          ratingSummary: {'state': 'rated', 'average': 4.9, 'count': 8},
        );
        await pumpDiscovery(
          tester,
          const ProfileScreen(),
          backend,
          device: _phone,
        );
        final l = _l(const Locale('en'));

        expect(find.text('Amina Bouzid'), findsOneWidget);
        expect(find.text(l.findTravelersIdentityVerified), findsOneWidget);
        expect(find.text('4.9'), findsOneWidget);
        expect(find.byIcon(Icons.star_rounded), findsOneWidget);
        expect(find.text('8 reviews'), findsOneWidget);
        expect(
          find.text(l.profileCompletedDeliveries.toUpperCase()),
          findsOneWidget,
        );
        expect(find.text('12'), findsOneWidget);
        expect(find.text(l.publicProfileTitle), findsNothing);

        await tester.tap(find.text(l.profileViewPublicProfile));
        await tester.pumpAndSettle();
        expect(find.textContaining('at profile-public'), findsOneWidget);
      },
    );

    testWidgets('the sections carry the account hub affordances', (
      tester,
    ) async {
      final backend = _memberBackend(
        me: _me(),
        supportEmail: 'help@example.test',
      );
      await pumpDiscovery(
        tester,
        const ProfileScreen(),
        backend,
        device: _tall,
      );
      final l = _l(const Locale('en'));

      for (final text in [
        l.profileTrustIdentity,
        l.profileMoney,
        l.profilePreferences,
        l.profileHelpAccount,
      ]) {
        expect(find.text(text), findsOneWidget, reason: text);
      }
      expect(find.text(l.profileRatingsAndReviews), findsOneWidget);
      expect(find.text(l.profileEarnings), findsOneWidget);
      expect(find.text(l.payoutMethodsTitle), findsOneWidget);
      expect(find.text(l.profilePublicAndRoutes), findsOneWidget);
      expect(find.text(l.alertsTitle), findsOneWidget);
      expect(find.text(l.profileNotificationSettings), findsOneWidget);
      expect(find.text(l.profileLanguage), findsOneWidget);
      expect(find.text(l.profileAppearance), findsOneWidget);
      expect(find.text(l.blockedPeopleTitle), findsOneWidget);
      expect(find.text(l.actionContactSupport), findsOneWidget);
      expect(find.text(l.profileTerms), findsOneWidget);
      expect(find.text(l.profilePrivacy), findsOneWidget);
      expect(find.text(l.authSignOut), findsOneWidget);
      expect(find.text(l.profileDeleteAccount), findsOneWidget);
    });
  });

  group('identity verification states', () {
    final cases =
        <
          ({
            String name,
            Map<String, dynamic> me,
            String label,
            String? action,
            String? body,
          })
        >[
          (
            name: 'not started',
            me: _me(kyc: false, kycStatus: 'unverified'),
            label: 'Not started',
            action: 'Start identity check',
            body: null,
          ),
          (
            name: 'submitted and under review',
            me: _me(kyc: false, kycStatus: 'pending'),
            label: 'Being reviewed',
            action: null,
            body:
                "We're reviewing your documents. This usually takes less than a day.",
          ),
          (
            name: 'rejected with the permitted reason',
            me: _me(
              kyc: false,
              kycStatus: 'rejected',
              rejection: 'Photo unclear',
            ),
            label: 'Not approved',
            action: 'Try again',
            body: 'Reason: Photo unclear',
          ),
        ];

    for (final kase in cases) {
      testWidgets('${kase.name} shows its state and action', (tester) async {
        final backend = _memberBackend(me: kase.me);
        await pumpDiscovery(
          tester,
          const ProfileScreen(),
          backend,
          device: _tall,
          extraRoutes: [marker(Routes.kyc, '/kyc')],
        );

        expect(find.text(kase.label), findsWidgets);
        if (kase.body != null) expect(find.text(kase.body!), findsOneWidget);
        if (kase.action != null) {
          final action = find.widgetWithText(AppButton, kase.action!);
          expect(action, findsOneWidget);
          await tester.ensureVisible(action);
          await tester.tap(action);
          await tester.pumpAndSettle();
          expect(find.textContaining('at kyc'), findsOneWidget);
        } else {
          expect(find.text('Start identity check'), findsNothing);
          expect(find.text('Try again'), findsNothing);
        }
      });
    }

    testWidgets('verified shows the state with no action to take', (
      tester,
    ) async {
      final backend = _memberBackend(me: _me());
      await pumpDiscovery(
        tester,
        const ProfileScreen(),
        backend,
        device: _tall,
      );
      expect(find.text('Identity verified'), findsOneWidget);
      expect(find.text('Verified'), findsOneWidget);
      expect(find.text('Start identity check'), findsNothing);
      expect(find.text('Try again'), findsNothing);
    });
  });

  group('guest profile', () {
    testWidgets('keeps only guest-safe entries and no account sections', (
      tester,
    ) async {
      final backend = discoveryBackend()
        ..on(
          'GET',
          '/api/support',
          const FakeResponse(200, {'email': 'help@example.test'}),
        );
      await _pumpGuest(tester, backend, const ProfileScreen());
      final l = _l(const Locale('en'));

      expect(find.text(l.guestProfileTitle), findsOneWidget);
      expect(find.text(l.authSignUp), findsOneWidget);
      expect(find.text(l.authSignIn), findsOneWidget);
      expect(find.text(l.profileLanguage), findsOneWidget);
      expect(find.text(l.profileAppearance), findsOneWidget);
      expect(find.text(l.guestHowItWorks), findsOneWidget);
      expect(find.text(l.profileTerms), findsOneWidget);
      expect(find.text(l.profilePrivacy), findsOneWidget);
      expect(find.text(l.actionContactSupport), findsOneWidget);

      for (final accountOnly in [
        l.profileTrustIdentity,
        l.profileVerification,
        l.profileMoney,
        l.profileEarnings,
        l.payoutMethodsTitle,
        l.profileRatingsAndReviews,
        l.profileDeleteAccount,
        l.authSignOut,
      ]) {
        expect(find.text(accountOnly), findsNothing, reason: accountOnly);
      }
    });
  });

  group('earnings overview', () {
    test('keeps EUR and DZD apart and counts each amount once', () {
      final payouts = [
        PayoutListItem.fromJson(
          _payoutItemJson(
            id: 1,
            reference: 'p-eur-paid',
            dealId: 11,
            displayState: 'paid',
            eurCents: 10000,
          ),
        ),
        PayoutListItem.fromJson(
          _payoutItemJson(
            id: 2,
            reference: 'p-dzd-paid',
            dealId: 12,
            displayState: 'paid',
            eurCents: 5000,
            settlement: 'DZD',
            dzd: 13000,
          ),
        ),
        // A repeated page row must not be counted twice.
        PayoutListItem.fromJson(
          _payoutItemJson(
            id: 2,
            reference: 'p-dzd-paid',
            dealId: 12,
            displayState: 'paid',
            eurCents: 5000,
            settlement: 'DZD',
            dzd: 13000,
          ),
        ),
        PayoutListItem.fromJson(
          _payoutItemJson(
            id: 3,
            reference: 'p-eur-protection',
            dealId: 13,
            displayState: 'protection_active',
            eurCents: 4000,
          ),
        ),
        PayoutListItem.fromJson(
          _payoutItemJson(
            id: 4,
            reference: 'p-eur-ready',
            dealId: 14,
            displayState: 'ready',
            eurCents: 3000,
          ),
        ),
        PayoutListItem.fromJson(
          _payoutItemJson(
            id: 5,
            reference: 'p-eur-held',
            dealId: 15,
            displayState: 'needs_attention',
            eurCents: 2000,
          ),
        ),
        PayoutListItem.fromJson(
          _payoutItemJson(
            id: 6,
            reference: 'p-dzd-protection',
            dealId: 17,
            displayState: 'protection_active',
            eurCents: 6000,
            settlement: 'DZD',
            dzd: 16000,
          ),
        ),
        // A payout tied to a live carrying deal is Expected, not Held.
        PayoutListItem.fromJson(
          _payoutItemJson(
            id: 7,
            reference: 'p-live-deal',
            dealId: 16,
            displayState: 'needs_attention',
            eurCents: 7000,
            blockingReason: 'payout_setup_required',
          ),
        ),
        PayoutListItem.fromJson(
          _payoutItemJson(
            id: 8,
            reference: 'p-awaiting-delivery',
            dealId: 23,
            displayState: 'awaiting_delivery',
            eurCents: 4000,
          ),
        ),
        // A legacy row without the mobile projection cannot be classified.
        PayoutListItem.fromJson({
          'id': 9,
          'deal_id': 24,
          'amount_eur_cents': 9999,
          'method': 'stripe',
          'status': 'paid',
          'reference': 'p-legacy',
        }),
      ];
      final deals = [
        Deal.fromJson(
          _dealJson(
            id: 16,
            travelerId: 42,
            activity: 'active',
            travelerMinor: 7000,
          ),
        ),
        Deal.fromJson(
          _dealJson(
            id: 18,
            travelerId: 42,
            activity: 'active',
            travelerMinor: 5000,
            status: 'offer_accepted',
          ),
        ),
        Deal.fromJson(
          _dealJson(
            id: 13,
            travelerId: 42,
            activity: 'completed',
            travelerMinor: 4000,
            status: 'protection_window',
            deliveryConfirmedAt: '2026-12-01T09:00:00Z',
          ),
        ),
        Deal.fromJson(
          _dealJson(
            id: 19,
            travelerId: 99,
            senderId: 42,
            activity: 'active',
            travelerMinor: 9000,
          ),
        ),
        Deal.fromJson(
          _dealJson(
            id: 20,
            travelerId: 42,
            activity: 'active',
            travelerMinor: null,
          ),
        ),
      ];

      final overview = computeEarningsOverview(
        payouts: payouts,
        deals: deals,
        accountId: 42,
      );
      expect(overview.currencies.map((c) => c.currency), ['EUR', 'DZD']);

      final eur = overview.currencies
          .firstWhere((c) => c.currency == 'EUR')
          .buckets;
      expect(eur[EarningsBucket.paidOut], Money.eurCents(10000));
      expect(eur[EarningsBucket.inProtection], Money.eurCents(4000));
      expect(eur[EarningsBucket.awaitingPayout], Money.eurCents(3000));
      expect(eur[EarningsBucket.held], Money.eurCents(2000));
      expect(eur[EarningsBucket.expected], Money.eurCents(12000));

      final dzd = overview.currencies
          .firstWhere((c) => c.currency == 'DZD')
          .buckets;
      expect(dzd[EarningsBucket.paidOut], Money.minor(13000, 'DZD', 0));
      expect(dzd[EarningsBucket.inProtection], Money.minor(16000, 'DZD', 0));
      expect(dzd[EarningsBucket.awaitingPayout], isNull);
      expect(dzd[EarningsBucket.held], isNull);
      expect(dzd[EarningsBucket.expected], isNull);
    });

    testWidgets(
      'shows per-currency buckets, names each parcel and opens its payout',
      (tester) async {
        final payouts = [
          _payoutItemJson(
            id: 1,
            reference: 'p-1',
            dealId: 11,
            displayState: 'paid',
            eurCents: 10000,
            tracking: 'WSL-AAAA1111',
          ),
          _payoutItemJson(
            id: 2,
            reference: 'p-2',
            dealId: 12,
            displayState: 'protection_active',
            eurCents: 5000,
            settlement: 'DZD',
            dzd: 13000,
            tracking: 'WSL-BBBB2222',
          ),
          // Active carrying deal 21: Expected, not Held, and counted once.
          _payoutItemJson(
            id: 3,
            reference: 'p-3',
            dealId: 21,
            displayState: 'needs_attention',
            eurCents: 7000,
            blockingReason: 'payout_setup_required',
            tracking: 'WSL-CCCC3333',
          ),
        ];
        final backend = _memberBackend(
          payouts: payouts,
          deals: [
            _dealJson(
              id: 21,
              travelerId: 42,
              activity: 'active',
              travelerMinor: 7000,
            ),
          ],
        );
        await pumpDiscovery(
          tester,
          const PayoutsScreen(),
          backend,
          device: _phone,
          extraRoutes: [marker(Routes.payoutDetail, '/payouts/:reference')],
        );
        final l = _l(const Locale('en'));
        const en = Locale('en');
        final eur100 = Money.eurCents(10000).format(en);
        final eur50 = Money.eurCents(5000).format(en);
        final eur70 = Money.eurCents(7000).format(en);
        final dzd13 = Money.minor(13000, 'DZD', 0).format(en);

        // The sum under protection leads, in the currency it settles in.
        final hero = find.byType(MoneyHero);
        expect(hero, findsOneWidget);
        expect(
          find.descendant(of: hero, matching: find.text(l.earningsOnTheWay)),
          findsOneWidget,
        );
        expect(
          find.descendant(of: hero, matching: find.text(dzd13)),
          findsOneWidget,
        );
        expect(find.text(l.earningsLineProtected(dzd13)), findsOneWidget);
        expect(find.text(l.earningsLineComing(dzd13)), findsNothing);

        // The last row is below the fold of the lazy list: bring it in, and
        // count built widgets whether on screen or not.
        await tester.scrollUntilVisible(find.text(l.earningsHowPaid), 200);
        Finder built(String text) => find.text(text, skipOffstage: false);

        // EUR paid out and Expected each appear in the totals and their row.
        // The carried deal is expected, never held.
        expect(built(l.earningsPaidSoFar), findsOneWidget);
        expect(built(l.earningsExpected), findsOneWidget);
        expect(built(l.earningsExpectedNote), findsOneWidget);
        expect(built(eur100), findsNWidgets(2));
        expect(built(eur70), findsNWidgets(2));
        // The DZD payout's row shows the dinars it settles in; its canonical
        // EUR column is on its own page, and added to nothing here.
        expect(built(eur50), findsNothing);
        expect(built(dzd13), findsNWidgets(2));

        expect(built('WSL-AAAA1111'), findsOneWidget);
        expect(built('WSL-BBBB2222'), findsOneWidget);
        expect(built('WSL-CCCC3333'), findsOneWidget);

        await tester.ensureVisible(find.text('WSL-AAAA1111'));
        await tester.tap(find.text('WSL-AAAA1111'));
        await tester.pumpAndSettle();
        expect(find.textContaining('at payout-detail'), findsOneWidget);
        expect(find.textContaining('p-1'), findsOneWidget);
      },
    );

    testWidgets('an incomplete history shows no understated payout totals', (
      tester,
    ) async {
      final row = _payoutItemJson(
        id: 1,
        reference: 'p-1',
        dealId: 11,
        displayState: 'paid',
        eurCents: 10000,
        tracking: 'WSL-AAAA1111',
      );
      final backend = _memberBackend()
        ..on(
          'GET',
          '/api/payouts',
          FakeResponse(200, {
            'count': 2,
            'next': 'https://example.test/api/payouts?page=2',
            'previous': null,
            'results': [row],
          }),
        );
      await pumpDiscovery(
        tester,
        const PayoutsScreen(),
        backend,
        device: _phone,
      );
      final l = _l(const Locale('en'));

      expect(find.byType(MoneyHero), findsNothing);
      expect(find.text(l.earningsPaidSoFar), findsNothing);
      expect(find.text('WSL-AAAA1111'), findsOneWidget);
      expect(find.text(l.payoutHistoryLoadMore), findsOneWidget);
    });
  });

  group('public profile', () {
    testWidgets(
      'shows only public trust info, compact routes, reviews and trips',
      (tester) async {
        final profile = {
          ..._personProfile(routes: [usualRouteFixture()]),
          'email': 'samira.private@example.com',
          'phone': '+213555000111',
          'payout_details': 'secret payout',
        };
        final backend = discoveryBackend()
          ..on(
            'GET',
            '/api/discovery/people/p-1',
            FakeResponse(
              200,
              _personPage(
                profile: profile,
                trips: [tripCardFixture(11, name: 'Samira')],
              ),
            ),
          )
          ..on(
            'GET',
            '/api/discovery/people/p-1/reviews',
            FakeResponse(200, _reviewsPage()),
          );
        await pumpDiscovery(
          tester,
          const PersonScreen(profileId: 'p-1'),
          backend,
          device: _tall,
          extraRoutes: [marker(Routes.reviewsPerson, '/reviews/person/:id')],
        );
        final l = _l(const Locale('en'));

        expect(find.text('Samira'), findsWidgets);
        expect(find.text(l.findTravelersIdentityVerified), findsOneWidget);
        expect(find.text('4.8 · 24 reviews'), findsOneWidget);
        expect(find.text('7 deliveries'), findsOneWidget);
        expect(find.text(l.personUsualRoutes), findsOneWidget);
        expect(find.text('Paris ↔ Algiers'), findsOneWidget);
        expect(find.text(l.reviewsTitle), findsOneWidget);
        expect(find.text('Careful and on time'), findsOneWidget);
        expect(find.text('on time'), findsOneWidget);
        expect(find.text(l.actionSeeAll), findsOneWidget);
        expect(find.text(l.personTrips('Samira')), findsOneWidget);
        expect(find.byTooltip(l.listingSafetyMenu), findsOneWidget);

        for (final private in [
          'samira.private@example.com',
          '+213555000111',
          'secret payout',
          l.profileEarnings,
          l.authSignOut,
        ]) {
          expect(find.textContaining(private), findsNothing, reason: private);
        }
        expect(find.text(l.profileDeleteAccount), findsNothing);

        await tester.tap(find.text(l.actionSeeAll));
        await tester.pumpAndSettle();
        expect(find.textContaining('at reviews-person'), findsOneWidget);
      },
    );

    testWidgets('an unverified person is shown as not verified, not hidden', (
      tester,
    ) async {
      final backend = discoveryBackend()
        ..on(
          'GET',
          '/api/discovery/people/p-1',
          FakeResponse(
            200,
            _personPage(
              profile: _personProfile(
                verified: false,
                rating: null,
                deliveries: 0,
              ),
            ),
          ),
        );
      await pumpDiscovery(
        tester,
        const PersonScreen(profileId: 'p-1'),
        backend,
        device: _phone,
      );
      final l = _l(const Locale('en'));

      expect(find.text(l.identityNotVerified), findsOneWidget);
      expect(find.text('New'), findsOneWidget);
      expect(find.text('No deliveries yet'), findsOneWidget);
      expect(find.text(l.reviewsTitle), findsNothing);
    });

    testWidgets('the own-profile preview says what hiding changes', (
      tester,
    ) async {
      final routes = [usualRouteFixture()];
      final backend = discoveryBackend()
        ..on(
          'GET',
          '/api/discovery/profile/me',
          FakeResponse(200, {
            ...ownProfileFixture(routes: routes),
            'card': {
              ...profileCardFixture(id: 'me', name: 'Amina', routes: routes),
              'rating': {'state': 'rated', 'average': 4.9, 'count': 12},
              'completed_deliveries': 5,
            },
          }),
        );
      await pumpDiscovery(
        tester,
        const PublicProfileScreen(),
        backend,
        device: _tall,
      );
      final l = _l(const Locale('en'));

      expect(find.text(l.publicHiddenEffect), findsOneWidget);
      expect(find.text('Amina'), findsWidgets);
      expect(find.text('4.9 · 12 reviews'), findsOneWidget);
      expect(find.text('5 deliveries'), findsOneWidget);
      expect(find.text('Paris ↔ Algiers'), findsWidgets);
    });
  });

  group('review screen', () {
    testWidgets('shows the context, tags and lets Maybe later leave silently', (
      tester,
    ) async {
      final backend = _reviewBackend();
      await pumpDiscovery(
        tester,
        const RateScreen(dealId: 7),
        backend,
        device: _phone,
      );
      final l = _l(const Locale('en'));

      expect(find.text(l.ratingTitle), findsOneWidget);
      expect(find.text(l.ratingScreenTitle), findsOneWidget);
      expect(find.text('Karim'), findsOneWidget);
      expect(find.byType(AppAvatar), findsOneWidget);
      expect(find.text('Winter clothes'), findsOneWidget);
      expect(find.text('Paris'), findsOneWidget);
      expect(find.text('Algiers'), findsOneWidget);
      expect(find.byIcon(Icons.star_outline_rounded), findsNWidgets(5));
      expect(find.text('on time'), findsOneWidget);
      expect(find.text('careful'), findsOneWidget);
      await tester.scrollUntilVisible(
        find.text(l.ratingCommentLabel),
        150,
        scrollable: _verticalScroll.first,
      );
      expect(find.text(l.ratingCommentLabel), findsOneWidget);
      expect(find.text(l.ratingSubmit), findsOneWidget);
      expect(find.text(l.ratingMaybeLater), findsOneWidget);
      final submit = tester.widget<AppButton>(
        find.widgetWithText(AppButton, l.ratingSubmit),
      );
      expect(submit.onPressed, isNull, reason: 'a review needs a score');

      await tester.tap(find.text(l.ratingMaybeLater));
      await tester.pumpAndSettle();

      expect(find.byType(RateScreen), findsNothing);
      expect(backend.to('POST', '/api/deals/7/ratings'), isEmpty);
    });

    testWidgets(
      'submits the score, tags and comment, then says the blind rule',
      (tester) async {
        final posts = <RecordedRequest>[];
        final backend = _reviewBackend(posts: posts);
        await pumpDiscovery(
          tester,
          const RateScreen(dealId: 7),
          backend,
          device: _phone,
        );
        final l = _l(const Locale('en'));

        await tester.tap(find.byIcon(Icons.star_outline_rounded).at(4));
        await tester.pump();
        await tester.scrollUntilVisible(
          find.text('on time'),
          150,
          scrollable: _verticalScroll.first,
        );
        await tester.tap(find.text('on time'));
        await tester.pump();
        await tester.scrollUntilVisible(
          find.byType(TextFormField),
          150,
          scrollable: _verticalScroll.first,
        );
        await tester.enterText(find.byType(TextFormField), 'Careful and kind');
        await tester.pump();
        await tester.tap(find.text(l.ratingSubmit));
        await tester.pumpAndSettle();

        expect(posts, hasLength(1));
        expect(posts.single.body, {
          'score': 5,
          'tags': ['on_time'],
          'comment': 'Careful and kind',
        });
        expect(find.text(l.ratingTitle), findsNothing);
        expect(find.text(l.ratingReviewSubmitted), findsOneWidget);
        expect(find.text(l.ratingSubmittedBlindBody), findsOneWidget);

        await tester.tap(find.text(l.actionDone));
        await tester.pumpAndSettle();
        expect(find.byType(RateScreen), findsNothing);
      },
    );

    testWidgets(
      'an already submitted review shows the published state wording',
      (tester) async {
        final backend = _reviewBackend(submitted: true);
        await pumpDiscovery(
          tester,
          const RateScreen(dealId: 7),
          backend,
          device: _phone,
        );
        final l = _l(const Locale('en'));

        expect(find.text(l.ratingReviewSubmitted), findsOneWidget);
        expect(find.text(l.ratingSubmittedBlindBody), findsOneWidget);
        expect(find.text(l.ratingMaybeLater), findsNothing);
        expect(find.text(l.ratingSubmit), findsNothing);
      },
    );

    testWidgets('a revealed pair shows the mutual visibility wording', (
      tester,
    ) async {
      final backend = _reviewBackend(submitted: true, bothSides: true);
      await pumpDiscovery(
        tester,
        const RateScreen(dealId: 7),
        backend,
        device: _phone,
      );
      final l = _l(const Locale('en'));

      expect(find.text(l.ratingReviewSubmitted), findsOneWidget);
      expect(find.text(l.ratingRevealedNote), findsOneWidget);
    });
  });

  group('layout in English and Arabic RTL at 360 x 760, 1.3x text', () {
    for (final locale in const [Locale('en'), Locale('ar')]) {
      testWidgets('profile hub in ${locale.languageCode}', (tester) async {
        final backend = _memberBackend(
          me: _me(name: 'Amina Bouzid'),
          completed: 12,
          ratingSummary: {'state': 'rated', 'average': 4.9, 'count': 8},
          supportEmail: 'help@example.test',
        );
        await pumpDiscovery(
          tester,
          const ProfileScreen(),
          backend,
          locale: locale,
          device: _rtlPhone,
        );
        _expectDirection(tester, locale);
        expect(tester.takeException(), isNull);
        await tester.drag(_verticalScroll.first, const Offset(0, -1600));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      });

      testWidgets('earnings in ${locale.languageCode}', (tester) async {
        final backend = _memberBackend(
          payouts: [
            _payoutItemJson(
              id: 1,
              reference: 'p-1',
              dealId: 11,
              displayState: 'paid',
              eurCents: 10000,
              tracking: 'WSL-AAAA1111',
            ),
            _payoutItemJson(
              id: 2,
              reference: 'p-2',
              dealId: 12,
              displayState: 'protection_active',
              eurCents: 5000,
              settlement: 'DZD',
              dzd: 13000,
              tracking: 'WSL-BBBB2222',
            ),
          ],
          deals: [
            _dealJson(
              id: 21,
              travelerId: 42,
              activity: 'active',
              travelerMinor: 7000,
            ),
          ],
        );
        await pumpDiscovery(
          tester,
          const PayoutsScreen(),
          backend,
          locale: locale,
          device: _rtlPhone,
        );
        _expectDirection(tester, locale);
        expect(tester.takeException(), isNull);
        await tester.drag(_verticalScroll.first, const Offset(0, -1200));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      });

      testWidgets('public profile in ${locale.languageCode}', (tester) async {
        final backend = discoveryBackend()
          ..on(
            'GET',
            '/api/discovery/people/p-1',
            FakeResponse(
              200,
              _personPage(trips: [tripCardFixture(11, name: 'Samira')]),
            ),
          )
          ..on(
            'GET',
            '/api/discovery/people/p-1/reviews',
            FakeResponse(200, _reviewsPage()),
          );
        await pumpDiscovery(
          tester,
          const PersonScreen(profileId: 'p-1'),
          backend,
          locale: locale,
          device: _rtlPhone,
        );
        _expectDirection(tester, locale);
        expect(tester.takeException(), isNull);
        await tester.drag(_verticalScroll.first, const Offset(0, -1200));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      });

      testWidgets('review in ${locale.languageCode}', (tester) async {
        final backend = _reviewBackend();
        await pumpDiscovery(
          tester,
          const RateScreen(dealId: 7),
          backend,
          locale: locale,
          device: _rtlPhone,
        );
        _expectDirection(tester, locale);
        expect(tester.takeException(), isNull);
        await tester.drag(_verticalScroll.first, const Offset(0, -700));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      });
    }
  });

  group('screenshots', () {
    testWidgets('profile in English and Arabic', (tester) async {
      for (final language in const ['en', 'ar']) {
        final boundary = GlobalKey();
        final backend = _memberBackend(
          me: _me(),
          completed: 12,
          ratingSummary: {'state': 'rated', 'average': 4.9, 'count': 8},
          supportEmail: 'help@example.test',
        );
        await pumpDiscovery(
          tester,
          const ProfileScreen(),
          backend,
          locale: Locale(language),
          device: _phone,
          captureBoundary: boundary,
        );
        expect(tester.takeException(), isNull);
        await saveUxScreenshot(tester, boundary, 'profile-$language');
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pumpAndSettle();
      }
    });

    testWidgets('earnings in English', (tester) async {
      final boundary = GlobalKey();
      final backend = _memberBackend(
        payouts: [
          _payoutItemJson(
            id: 1,
            reference: 'p-1',
            dealId: 11,
            displayState: 'paid',
            eurCents: 10000,
            tracking: 'WSL-AAAA1111',
          ),
          _payoutItemJson(
            id: 2,
            reference: 'p-2',
            dealId: 12,
            displayState: 'protection_active',
            eurCents: 5000,
            settlement: 'DZD',
            dzd: 13000,
            tracking: 'WSL-BBBB2222',
          ),
        ],
        deals: [
          _dealJson(
            id: 21,
            travelerId: 42,
            activity: 'active',
            travelerMinor: 7000,
          ),
        ],
      );
      await pumpDiscovery(
        tester,
        const PayoutsScreen(),
        backend,
        device: _phone,
        captureBoundary: boundary,
      );
      expect(tester.takeException(), isNull);
      await saveUxScreenshot(tester, boundary, 'earnings-en');
    });

    testWidgets('public profile in English', (tester) async {
      final boundary = GlobalKey();
      final backend = discoveryBackend()
        ..on(
          'GET',
          '/api/discovery/people/p-1',
          FakeResponse(
            200,
            _personPage(trips: [tripCardFixture(11, name: 'Samira')]),
          ),
        )
        ..on(
          'GET',
          '/api/discovery/people/p-1/reviews',
          FakeResponse(200, _reviewsPage()),
        );
      await pumpDiscovery(
        tester,
        const PersonScreen(profileId: 'p-1'),
        backend,
        device: _phone,
        captureBoundary: boundary,
      );
      expect(tester.takeException(), isNull);
      await saveUxScreenshot(tester, boundary, 'public-profile-en');
    });

    testWidgets('review in English', (tester) async {
      final boundary = GlobalKey();
      final backend = _reviewBackend();
      await pumpDiscovery(
        tester,
        const RateScreen(dealId: 7),
        backend,
        device: _phone,
        captureBoundary: boundary,
      );
      expect(tester.takeException(), isNull);
      await saveUxScreenshot(tester, boundary, 'review-en');
    });
  });
}

void _expectDirection(WidgetTester tester, Locale locale) {
  expect(
    Directionality.of(tester.element(find.byType(Scaffold).first)),
    locale.languageCode == 'ar' ? TextDirection.rtl : TextDirection.ltr,
  );
}

/// Profile hub, earnings, the public profile and the review form.
List<UxMatrixScreen> uxProfileMatrixScreens() => [
  UxMatrixScreen(
    name: 'Profile hub',
    pump: (tester, device, locale) async {
      final backend = _memberBackend(
        me: _me(name: 'Amina Bouzid'),
        completed: 12,
        ratingSummary: {'state': 'rated', 'average': 4.9, 'count': 8},
        supportEmail: 'help@example.test',
      );
      await pumpDiscovery(
        tester,
        const ProfileScreen(),
        backend,
        locale: locale,
        device: device,
      );
    },
    primary: (_, l, _) =>
        find.widgetWithText(AppButton, l.profileViewPublicProfile),
  ),
  UxMatrixScreen(
    name: 'Earnings',
    pump: (tester, device, locale) async {
      final backend = _memberBackend(
        payouts: [
          _payoutItemJson(
            id: 1,
            reference: 'p-1',
            dealId: 11,
            displayState: 'paid',
            eurCents: 10000,
            tracking: 'WSL-AAAA1111',
          ),
          _payoutItemJson(
            id: 2,
            reference: 'p-2',
            dealId: 12,
            displayState: 'protection_active',
            eurCents: 5000,
            settlement: 'DZD',
            dzd: 13000,
            tracking: 'WSL-BBBB2222',
          ),
        ],
        deals: [
          _dealJson(
            id: 21,
            travelerId: 42,
            activity: 'active',
            travelerMinor: 7000,
          ),
        ],
      );
      await pumpDiscovery(
        tester,
        const PayoutsScreen(),
        backend,
        locale: locale,
        device: device,
      );
    },
    primary: (_, _, _) => find.text('WSL-AAAA1111'),
  ),
  UxMatrixScreen(
    name: 'Public profile',
    pump: (tester, device, locale) async {
      final backend = discoveryBackend()
        ..on(
          'GET',
          '/api/discovery/people/p-1',
          FakeResponse(
            200,
            _personPage(trips: [tripCardFixture(11, name: 'Samira')]),
          ),
        )
        ..on(
          'GET',
          '/api/discovery/people/p-1/reviews',
          FakeResponse(200, _reviewsPage()),
        );
      await pumpDiscovery(
        tester,
        const PersonScreen(profileId: 'p-1'),
        backend,
        locale: locale,
        device: device,
      );
    },
    primary: (_, l, _) => find.text(l.actionSeeAll),
  ),
  UxMatrixScreen(
    name: 'Public profile preview',
    pump: (tester, device, locale) async {
      final routes = [usualRouteFixture()];
      final backend = discoveryBackend()
        ..on(
          'GET',
          '/api/discovery/profile/me',
          FakeResponse(200, {
            ...ownProfileFixture(routes: routes),
            'card': {
              ...profileCardFixture(id: 'me', name: 'Amina', routes: routes),
              'rating': {'state': 'rated', 'average': 4.9, 'count': 12},
              'completed_deliveries': 5,
            },
          }),
        );
      await pumpDiscovery(
        tester,
        const PublicProfileScreen(),
        backend,
        locale: locale,
        device: device,
      );
    },
    primary: (_, l, _) => find.text(l.publicShowSwitch),
  ),
  UxMatrixScreen(
    name: 'Review',
    pump: (tester, device, locale) async {
      await pumpDiscovery(
        tester,
        const RateScreen(dealId: 7),
        _reviewBackend(),
        locale: locale,
        device: device,
      );
    },
    primary: (_, l, _) => find.widgetWithText(AppButton, l.ratingSubmit),
  ),
];
