/// The profile overview uses current V1 account facts.
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shiptrip/app/app_state.dart';
import 'package:shiptrip/core/session/session.dart';
import 'package:shiptrip/design/components/primitives.dart';
import 'package:shiptrip/domain/account.dart';
import 'package:shiptrip/domain/communication_language.dart';
import 'package:shiptrip/domain/find_travelers.dart';
import 'package:shiptrip/domain/rating.dart';
import 'package:shiptrip/features/profile/profile_screen.dart';

import 'flutter_test_config.dart';
import 'support/fake_api.dart';
import 'support/harness.dart';

Account _account({
  String fullName = 'Amina Bouzid',
  bool verified = true,
  KycStatus kycStatus = KycStatus.verified,
  DateTime? joined,
}) => Account(
  id: 42,
  email: 'amina@example.com',
  fullName: fullName,
  phone: '',
  wilaya: '',
  role: AccountRole.both,
  preferredLanguage: CommunicationLanguage.french,
  termsAccepted: true,
  isEmailVerified: verified,
  isPhoneVerified: false,
  isKycVerified: verified,
  kycStatus: kycStatus,
  dateJoined: joined,
);

ProviderContainer _container({
  required Account account,
  required int completedDeals,
  required List<Rating> ratings,
}) => ProviderContainer(
  overrides: [
    tokenStoreProvider.overrideWithValue(FakeTokenStore()),
    accountProvider.overrideWithValue(account),
    completedDealsCountProvider.overrideWith(
      (ref) => AsyncData(completedDeals),
    ),
    ownRatingSummaryProvider.overrideWith(
      (ref) => AsyncData(_summary(ratings)),
    ),
    supportEmailProvider.overrideWith((ref) async => null),
    unreadNotificationsProvider.overrideWith((ref) => const AsyncData(0)),
  ],
);

void main() {
  test('completed activity uses the paginated server total', () async {
    final backend = FakeBackend()
      ..on(
        'GET',
        '/api/deals',
        const FakeResponse(200, {
          'count': 47,
          'next': null,
          'results': <Object>[],
        }),
      );
    final container = containerFor(backend);
    addTearDown(container.dispose);
    final subscription = container.listen(
      completedDealsCountProvider,
      (_, _) {},
      fireImmediately: true,
    );
    addTearDown(subscription.close);

    await _waitFor(() => container.read(completedDealsCountProvider).hasValue);
    expect(container.read(completedDealsCountProvider).requireValue, 47);
  });

  testWidgets('populated overview uses current authoritative facts', (
    tester,
  ) async {
    final container = _container(
      account: _account(joined: DateTime(2026, 1, 4)),
      completedDeals: 2,
      ratings: const [
        Rating(id: 1, dealId: 1, score: 5, tags: [], isRevealed: true),
        Rating(id: 2, dealId: 2, score: 4, tags: [], isRevealed: true),
      ],
    );

    await pumpApp(tester, const ProfileScreen(), container: container);
    await tester.pumpAndSettle();

    expect(find.text('Amina Bouzid'), findsOneWidget);
    expect(find.text('Identity verified'), findsOneWidget);
    expect(find.text('4.5'), findsOneWidget);
    expect(find.byIcon(Icons.star_rounded), findsOneWidget);
    expect(find.text('2 deliveries'), findsOneWidget);
    expect(find.text('My earnings'), findsOneWidget);
    expect(find.text('What others see'), findsOneWidget);
    // How many reviews the score rests on sits on the row that opens them.
    expect(
      find.descendant(
        of: find.widgetWithText(AppRow, 'My reviews'),
        matching: find.text('2'),
      ),
      findsOneWidget,
    );
    await tester.scrollUntilVisible(find.text('Email verified'), 240);
    expect(find.text('Email verified'), findsOneWidget);
    await tester.scrollUntilVisible(find.text('Delete account'), 240);
    expect(find.text('Sign out'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('partially populated overview remains explicit and stable', (
    tester,
  ) async {
    final container = _container(
      account: _account(
        fullName: '',
        verified: false,
        kycStatus: KycStatus.unknown,
      ),
      completedDeals: 0,
      ratings: const [],
    );

    await pumpApp(
      tester,
      const ProfileScreen(),
      container: container,
      device: DeviceProfile.smallAndroid,
    );
    await tester.pumpAndSettle();

    expect(find.text('amina@example.com'), findsWidgets);
    expect(find.text('Not started'), findsWidgets);
    expect(find.text('Start identity check'), findsOneWidget);
    expect(find.text('No reviews yet'), findsOneWidget);
    expect(find.textContaining('With Wassla since'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('footer names the installed version and build', (tester) async {
    final container = _container(
      account: _account(),
      completedDeals: 0,
      ratings: const [],
    );

    await pumpApp(tester, const ProfileScreen(), container: container);
    await tester.pumpAndSettle();

    final footer = find.text('Version $testAppVersion ($testBuildNumber)');
    await tester.scrollUntilVisible(footer, 300);
    expect(footer, findsOneWidget);
    expect(find.text('Version 1.0.0'), findsNothing);
  });
}

Future<void> _waitFor(bool Function() condition) async {
  for (var attempt = 0; attempt < 100; attempt++) {
    if (condition()) return;
    await Future<void>.delayed(const Duration(milliseconds: 5));
  }
  throw StateError('Provider did not settle.');
}

/// What the server's own-rating summary says for [ratings] (the test states
/// the figure; the app does no arithmetic).
TravelerRating _summary(List<Rating> ratings) => ratings.isEmpty
    ? const TravelerRating(state: TravelerRatingState.unrated, count: 0)
    : TravelerRating(
        state: TravelerRatingState.rated,
        count: ratings.length,
        average: double.parse(
          (ratings.fold<int>(0, (a, r) => a + r.score) / ratings.length)
              .toStringAsFixed(1),
        ),
      );
