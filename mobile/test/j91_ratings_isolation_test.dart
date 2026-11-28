import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shiptrip/app/app_state.dart';
import 'package:shiptrip/core/session/session.dart';
import 'package:shiptrip/domain/rating.dart';

import 'support/fake_api.dart';

Future<List<Rating>> _ratingsReady(ProviderContainer container) async {
  for (var attempt = 0; attempt < 20; attempt++) {
    final value = container.read(receivedRatingsProvider);
    if (value.hasValue) return value.requireValue;
    await Future<void>.delayed(Duration.zero);
  }
  throw StateError('Ratings did not load');
}

/// The container after [container]'s sign-in ended, kept listening to the
/// ratings as the screen showing them would.
ProviderContainer _following(ProviderContainer container) {
  final next = afterEnd(container);
  next.listen(receivedRatingsProvider, (_, _) {});
  return next;
}

Map<String, Object?> _rating(String comment) => {
  'id': 101,
  'deal_id': 55,
  'score': 5,
  'tags': ['punctual'],
  'comment': comment,
  'created_at': '2026-09-01T10:00:00Z',
};

void main() {
  test(
    'A ratings clear on logout and B never observes A provider data',
    () async {
      var accountId = 42;
      var ratingsCalls = 0;
      final backend = FakeBackend()
        ..handle('GET', '/api/me', (_) {
          return FakeResponse(200, {...meFixture(), 'id': accountId});
        })
        ..handle('GET', '/api/users/me/ratings', (_) {
          ratingsCalls++;
          return FakeResponse(200, [
            _rating(accountId == 42 ? 'A private' : 'B private'),
          ]);
        })
        ..on('POST', '/api/auth/sign-out', const FakeResponse(205))
        ..handle(
          'POST',
          '/api/auth/sign-in',
          (_) => signInAnswer(user: {...meFixture(), 'id': accountId}),
        );
      final container = containerFor(backend);
      addTearDown(container.dispose);
      await launch(container);
      container.listen(receivedRatingsProvider, (_, _) {});

      expect((await _ratingsReady(container)).single.comment, 'A private');
      await container.read(sessionProvider.notifier).signOut();
      // A's container goes with A (S-4); the next one starts empty.
      final next = _following(container);
      expect(next.read(receivedRatingsProvider).requireValue, isEmpty);

      accountId = 99;
      await next
          .read(sessionProvider.notifier)
          .signIn(email: 'next@example.com', password: 'secret');
      expect(next.read(accountProvider)?.id, 99);
      expect(
        next
            .read(receivedRatingsProvider)
            .value
            ?.any((rating) => rating.comment == 'A private'),
        isNot(true),
      );
      expect((await _ratingsReady(next)).single.comment, 'B private');
      expect(ratingsCalls, 2);
    },
  );

  test(
    'A logout and A login fetches changed ratings in the new session',
    () async {
      var comment = 'A old';
      var ratingsCalls = 0;
      final backend = FakeBackend()
        ..on('GET', '/api/me', FakeResponse(200, meFixture()))
        ..handle('GET', '/api/users/me/ratings', (_) {
          ratingsCalls++;
          return FakeResponse(200, [_rating(comment)]);
        })
        ..on('POST', '/api/auth/sign-out', const FakeResponse(205))
        ..on('POST', '/api/auth/sign-in', signInAnswer(sid: 'sid-a2'));
      final container = containerFor(backend);
      addTearDown(container.dispose);
      await launch(container);
      container.listen(receivedRatingsProvider, (_, _) {});

      expect((await _ratingsReady(container)).single.comment, 'A old');
      await container.read(sessionProvider.notifier).signOut();
      final next = _following(container);
      expect(next.read(receivedRatingsProvider).requireValue, isEmpty);
      comment = 'A updated';
      await next
          .read(sessionProvider.notifier)
          .signIn(email: 'next@example.com', password: 'secret');
      expect(
        next
            .read(receivedRatingsProvider)
            .value
            ?.any((rating) => rating.comment == 'A old'),
        isNot(true),
      );
      expect((await _ratingsReady(next)).single.comment, 'A updated');
      expect(ratingsCalls, 2);
    },
  );

  test(
    'an in-flight A rating response cannot enter B provider state',
    () async {
      var accountId = 42;
      final started = Completer<void>();
      final oldResponse = Completer<FakeResponse>();
      final backend = FakeBackend()
        ..handle('GET', '/api/me', (_) {
          return FakeResponse(200, {...meFixture(), 'id': accountId});
        })
        ..handle('GET', '/api/users/me/ratings', (_) {
          if (accountId == 42) {
            started.complete();
            return oldResponse.future;
          }
          return FakeResponse(200, [_rating('B private')]);
        })
        ..on('POST', '/api/auth/sign-out', const FakeResponse(205))
        ..handle(
          'POST',
          '/api/auth/sign-in',
          (_) => signInAnswer(user: {...meFixture(), 'id': accountId}),
        );
      final container = containerFor(backend);
      addTearDown(container.dispose);
      await launch(container);
      container.listen(receivedRatingsProvider, (_, _) {});
      await started.future;

      await container.read(sessionProvider.notifier).signOut();
      final next = _following(container);
      expect(next.read(receivedRatingsProvider).requireValue, isEmpty);
      accountId = 99;
      await next
          .read(sessionProvider.notifier)
          .signIn(email: 'next@example.com', password: 'secret');
      expect((await _ratingsReady(next)).single.comment, 'B private');

      oldResponse.complete(FakeResponse(200, [_rating('A late')]));
      await Future<void>.delayed(Duration.zero);
      expect(
        next.read(receivedRatingsProvider).requireValue.single.comment,
        'B private',
      );
    },
  );
}
