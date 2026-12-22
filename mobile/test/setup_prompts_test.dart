/// Setup suggestions: the per-account claim behind them, and when Home's
/// usual-routes prompt and Browse's ID prompt may appear.
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shiptrip/app/discovery_state.dart';
import 'package:shiptrip/app/router.dart';
import 'package:shiptrip/core/session/session.dart';
import 'package:shiptrip/core/session/token_store.dart';
import 'package:shiptrip/domain/public_discovery.dart';
import 'package:shiptrip/features/home/setup_prompt.dart';

import 'support/discovery_harness.dart';
import 'support/fake_api.dart';

final _now = DateTime.utc(2026, 12, 19, 10);

Widget _host(Widget prompt) =>
    Scaffold(body: SingleChildScrollView(child: prompt));

Map<String, dynamic> _account({
  String role = 'both',
  bool kycVerified = true,
  String kycStatus = 'verified',
}) => {
  ...meFixture(),
  'role': role,
  'is_kyc_verified': kycVerified,
  'kyc_status': kycStatus,
};

FakeBackend _travelerBackend() => discoveryBackend()
  ..on(
    'GET',
    '/api/me',
    FakeResponse(
      200,
      _account(role: 'traveler', kycVerified: false, kycStatus: 'unverified'),
    ),
  );

const _idPrompt = BrowseSetupPrompt(
  filter: BrowseFilter(),
  watches: AlertWatch.requests,
);

bool _hasServerWrite(FakeBackend backend) =>
    backend.requests.any((r) => r.method != 'GET');

void main() {
  group('TokenStore setup prompt claim', () {
    test(
      'admits an account once, again after fourteen days, per account',
      () async {
        final storage = MemoryStorage();
        final store = TokenStore(storage);

        expect(await store.claimSetupPrompt(42, _now), isTrue);
        expect(storage.writes, 1);
        expect(DateTime.parse(storage.values.values.single), _now);

        expect(
          await store.claimSetupPrompt(
            42,
            _now.add(const Duration(days: 13, hours: 23)),
          ),
          isFalse,
        );
        expect(storage.writes, 1);

        expect(
          await store.claimSetupPrompt(42, _now.add(const Duration(days: 14))),
          isTrue,
        );
        expect(
          await store.claimSetupPrompt(42, _now.add(const Duration(days: 27))),
          isFalse,
        );
        expect(
          await store.claimSetupPrompt(42, _now.add(const Duration(days: 28))),
          isTrue,
        );

        // Another account on the same phone has its own cooldown.
        expect(await store.claimSetupPrompt(43, _now), isTrue);
      },
    );

    test('two parallel claims for one account admit exactly one', () async {
      final storage = MemoryStorage();
      final store = TokenStore(storage);

      final results = await Future.wait([
        store.claimSetupPrompt(42, _now),
        store.claimSetupPrompt(42, _now),
      ]);

      expect(results, [true, false]);
      expect(storage.writes, 1);
    });

    test('a second claim waits for the first to finish writing', () async {
      final storage = MemoryStorage();
      final store = TokenStore(storage);
      final gate = Completer<void>();
      storage.readGate = gate;

      final first = store.claimSetupPrompt(42, _now);
      final second = store.claimSetupPrompt(42, _now);
      await Future<void>.delayed(Duration.zero);
      expect(storage.writes, 0);

      gate.complete();
      expect(await first, isTrue);
      expect(await second, isFalse);
      expect(storage.writes, 1);
    });

    test('a storage read error refuses the claim without writing', () async {
      final storage = MemoryStorage()..readError = StateError('locked');
      final store = TokenStore(storage);

      expect(await store.claimSetupPrompt(42, _now), isFalse);
      expect(storage.writes, 0);
      expect(storage.values, isEmpty);
    });

    test(
      'a storage write error refuses the claim and keeps the account eligible',
      () async {
        final storage = MemoryStorage()..writeError = StateError('full');
        final store = TokenStore(storage);

        expect(await store.claimSetupPrompt(42, _now), isFalse);
        storage.writeError = null;
        expect(await store.claimSetupPrompt(42, _now), isTrue);
      },
    );

    test('an unreadable stored timestamp refuses the claim', () async {
      final storage = MemoryStorage();
      final store = TokenStore(storage);
      expect(await store.claimSetupPrompt(42, _now), isTrue);
      final key = storage.values.keys.single;
      storage.values[key] = 'not a date';
      final writes = storage.writes;

      expect(
        await store.claimSetupPrompt(42, _now.add(const Duration(days: 30))),
        isFalse,
      );
      expect(storage.values[key], 'not a date');
      expect(storage.writes, writes);
    });
  });

  group('Home usual-routes prompt', () {
    testWidgets(
      'an opted-in member with no routes sees it and opens the profile',
      (tester) async {
        final backend = discoveryBackend()
          ..on(
            'GET',
            '/api/discovery/profile/me',
            FakeResponse(
              200,
              ownProfileFixture(
                state: 'visible',
                discoverable: true,
                showPrompt: false,
              ),
            ),
          );
        final container = await pumpDiscovery(
          tester,
          _host(const HomeSetupPrompt()),
          backend,
          now: () => _now,
        );

        expect(find.text('Where do you usually travel?'), findsOneWidget);
        expect(find.text('Edit profile'), findsOneWidget);
        expect(_hasServerWrite(backend), isFalse);

        await tester.tap(find.text('Edit profile'));
        await tester.pumpAndSettle();

        expect(find.textContaining('at profile-public'), findsOneWidget);
        expect(_hasServerWrite(backend), isFalse);
        final tokens = container.read(tokenStoreProvider);
        expect(
          await tokens.claimSetupPrompt(42, _now.add(const Duration(days: 13))),
          isFalse,
        );
      },
    );

    for (final (reason, profile) in <(String, Map<String, dynamic>)>[
      (
        'a hidden profile',
        ownProfileFixture(state: 'hidden', discoverable: true),
      ),
      (
        'a disabled profile',
        ownProfileFixture(state: 'disabled', discoverable: true),
      ),
      (
        'a non-discoverable profile',
        ownProfileFixture(state: 'visible', discoverable: false),
      ),
      (
        'a pending opt-in card',
        ownProfileFixture(
          state: 'visible',
          discoverable: true,
          showPrompt: true,
        ),
      ),
      (
        'an already completed profile',
        ownProfileFixture(
          state: 'visible',
          discoverable: true,
          routes: [usualRouteFixture()],
        ),
      ),
    ]) {
      testWidgets('is hidden for $reason and claims nothing', (tester) async {
        final backend = discoveryBackend()
          ..on('GET', '/api/discovery/profile/me', FakeResponse(200, profile));
        final container = await pumpDiscovery(
          tester,
          _host(const HomeSetupPrompt()),
          backend,
          now: () => _now,
        );

        expect(find.text('Where do you usually travel?'), findsNothing);
        expect(find.text('Edit profile'), findsNothing);
        expect(_hasServerWrite(backend), isFalse);
        // The claim is still available: nothing was spent while hidden.
        expect(
          await container.read(tokenStoreProvider).claimSetupPrompt(42, _now),
          isTrue,
        );
      });
    }

    testWidgets('waits for deals before showing or spending the 14-day slot', (
      tester,
    ) async {
      final gate = Completer<FakeResponse>();
      final backend = discoveryBackend()
        ..on(
          'GET',
          '/api/discovery/profile/me',
          FakeResponse(
            200,
            ownProfileFixture(
              state: 'visible',
              discoverable: true,
              showPrompt: false,
            ),
          ),
        )
        ..handle('GET', '/api/deals', (_) => gate.future);
      final container = await pumpDiscovery(
        tester,
        _host(const HomeSetupPrompt()),
        backend,
        now: () => _now,
        settle: false,
      );
      for (var i = 0; i < 10; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
      expect(find.text('Where do you usually travel?'), findsNothing);

      gate.complete(FakeResponse(200, [dealFixture()]));
      await tester.pumpAndSettle();
      expect(find.text('Where do you usually travel?'), findsNothing);
      expect(
        await container
            .read(tokenStoreProvider)
            .claimSetupPrompt(42, _now.add(const Duration(days: 13))),
        isTrue,
      );
    });

    testWidgets('stays visible across a slow profile refresh', (tester) async {
      final backend = discoveryBackend()
        ..on(
          'GET',
          '/api/discovery/profile/me',
          FakeResponse(
            200,
            ownProfileFixture(
              state: 'visible',
              discoverable: true,
              showPrompt: false,
            ),
          ),
        );
      final container = await pumpDiscovery(
        tester,
        _host(const HomeSetupPrompt()),
        backend,
        now: () => _now,
      );
      expect(find.text('Where do you usually travel?'), findsOneWidget);

      final gate = Completer<FakeResponse>();
      backend.handle('GET', '/api/discovery/profile/me', (_) => gate.future);
      container.invalidate(ownProfileProvider);
      await tester.pump(const Duration(milliseconds: 50));
      expect(find.text('Where do you usually travel?'), findsOneWidget);

      gate.complete(
        FakeResponse(
          200,
          ownProfileFixture(
            state: 'visible',
            discoverable: true,
            showPrompt: false,
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Where do you usually travel?'), findsOneWidget);
    });
  });

  group('Browse traveler-ID prompt', () {
    testWidgets(
      'an unverified traveler with no active journey sees it and opens KYC',
      (tester) async {
        final backend = _travelerBackend();
        await pumpDiscovery(
          tester,
          _host(_idPrompt),
          backend,
          now: () => _now,
          extraRoutes: [marker(Routes.kyc, '/kyc')],
        );

        expect(find.text('Planning to carry parcels?'), findsOneWidget);
        expect(find.text('Verify my identity'), findsOneWidget);
        expect(_hasServerWrite(backend), isFalse);

        await tester.tap(find.text('Verify my identity'));
        await tester.pumpAndSettle();

        expect(find.textContaining('at ${Routes.kyc}'), findsOneWidget);
        expect(_hasServerWrite(backend), isFalse);
      },
    );

    testWidgets('dismissing hides it at once and spends the account claim', (
      tester,
    ) async {
      final backend = _travelerBackend();
      final container = await pumpDiscovery(
        tester,
        _host(_idPrompt),
        backend,
        now: () => _now,
      );

      expect(find.text('Planning to carry parcels?'), findsOneWidget);
      await tester.tap(find.byTooltip('Not now'));
      await tester.pumpAndSettle();

      expect(find.text('Planning to carry parcels?'), findsNothing);
      expect(find.text('Verify my identity'), findsNothing);
      final tokens = container.read(tokenStoreProvider);
      expect(
        await tokens.claimSetupPrompt(42, _now.add(const Duration(days: 13))),
        isFalse,
      );
      expect(
        await tokens.claimSetupPrompt(42, _now.add(const Duration(days: 14))),
        isTrue,
      );
      expect(
        await tokens.claimSetupPrompt(99, _now.add(const Duration(days: 13))),
        isTrue,
      );
    });

    for (final (reason, account, journeys)
        in <(String, Map<String, dynamic>, List<Map<String, dynamic>>)>[
          (
            'a verified traveler',
            _account(
              role: 'traveler',
              kycVerified: true,
              kycStatus: 'verified',
            ),
            const <Map<String, dynamic>>[],
          ),
          (
            'a pending check',
            _account(
              role: 'traveler',
              kycVerified: false,
              kycStatus: 'pending',
            ),
            const <Map<String, dynamic>>[],
          ),
          (
            'a rejected check',
            _account(
              role: 'traveler',
              kycVerified: false,
              kycStatus: 'rejected',
            ),
            const <Map<String, dynamic>>[],
          ),
          (
            'a sender-only account',
            _account(
              role: 'sender',
              kycVerified: false,
              kycStatus: 'unverified',
            ),
            const <Map<String, dynamic>>[],
          ),
          (
            'an active journey',
            _account(
              role: 'traveler',
              kycVerified: false,
              kycStatus: 'unverified',
            ),
            [liveJourneyFixture(1)],
          ),
        ]) {
      testWidgets('is hidden for $reason', (tester) async {
        final backend = discoveryBackend()
          ..on('GET', '/api/me', FakeResponse(200, account))
          ..on('GET', '/api/journeys', FakeResponse(200, journeys));
        await pumpDiscovery(tester, _host(_idPrompt), backend, now: () => _now);

        expect(find.text('Planning to carry parcels?'), findsNothing);
        expect(find.text('Verify my identity'), findsNothing);
        expect(_hasServerWrite(backend), isFalse);
      });
    }
  });
}
