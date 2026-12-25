/// Guest checkout contract and receipt-email coverage.
///
/// The anonymous payer owns no Wassla identity. The only new input on this
/// surface is the mailbox used for the provider-independent receipt/failure/
/// refund messages; the server still owns every amount and the hosted provider
/// still owns card details.
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shiptrip/data/repositories.dart';
import 'package:shiptrip/domain/payment.dart';
import 'package:shiptrip/features/guest/guest_pay_screen.dart';
import 'package:shiptrip/l10n/app_localizations.dart';

import 'support/fake_api.dart';
import 'support/harness.dart';

FakeResponse _checkoutResponse(RecordedRequest request) => FakeResponse(201, {
  'checkout_url': 'https://checkout.example/session',
  'provider': request.body['provider'],
  'payment_currency': 'EUR',
  'amount_eur_cents': 4200,
  'expires_at': '2026-09-01T00:00:00Z',
});

FakeResponse _quote({String checkoutState = 'ready'}) => FakeResponse(200, {
  'amount_eur_cents': 4200,
  'currency': 'EUR',
  'description': 'Payment for a Wassla delivery',
  'expires_at': '2026-09-01T00:00:00Z',
  'providers': [
    {
      'provider': 'stripe',
      'available': true,
      'payment_currency': 'EUR',
      'supports_guest_payment': true,
      'unavailable_reason': '',
    },
  ],
  'checkout_state': checkoutState,
});

FakeBackend _guestBackend({FakeHandler? checkout, FakeHandler? quote}) =>
    FakeBackend()
      ..handle('GET', '/pay/guest/opaque', quote ?? (_) => _quote())
      ..handle(
        'POST',
        '/api/payments/guest/opaque/checkout',
        checkout ?? _checkoutResponse,
      );

/// Ticks the required Terms box: nothing may be paid before it.
Future<void> _acceptTerms(WidgetTester tester) async {
  final box = find.byType(Checkbox);
  if (box.evaluate().isEmpty) {
    await tester.scrollUntilVisible(
      box,
      200,
      scrollable: find.byType(Scrollable).first,
    );
  }
  await tester.ensureVisible(box);
  await tester.pumpAndSettle();
  await tester.tap(box);
  await tester.pump();
}

void main() {
  testWidgets('C1 guest refusal refreshes to one generic unavailable state', (
    tester,
  ) async {
    var refused = false;
    final backend = _guestBackend(
      checkout: (_) {
        refused = true;
        return const FakeResponse(409, {
          'code': 'payment_unavailable',
          'detail': 'private fixture refusal',
        });
      },
      quote: (_) => refused
          ? const FakeResponse(200, {
              'providers': [],
              'checkout_state': 'ready',
              'payment_options_reason': 'payment_unavailable',
            })
          : _quote(),
    );
    await pumpApp(
      tester,
      const GuestPayScreen(token: 'opaque'),
      container: containerFor(backend),
    );
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField), 'payer@example.eu');
    await _acceptTerms(tester);
    await tester.tap(find.text('Pay €42'));
    await tester.pumpAndSettle();
    expect(
      find.text('No payment methods are available for this link right now.'),
      findsOneWidget,
    );
    expect(find.textContaining('private fixture refusal'), findsNothing);
    expect(find.text('Card'), findsNothing);
    expect(find.text('Pay €42'), findsNothing);
    expect(backend.to('GET', '/api/payments/providers'), isEmpty);
    expect(
      backend.requests.where(
        (request) => request.headers.containsKey('Authorization'),
      ),
      isEmpty,
    );
  });

  testWidgets('Pay stays refused until the Terms box is ticked, and the '
      'checkout carries the acceptance', (tester) async {
    final backend = _guestBackend(
      checkout: (_) => const FakeResponse(503, {'code': 'payment_unavailable'}),
    );
    await pumpApp(
      tester,
      const GuestPayScreen(token: 'opaque'),
      container: containerFor(backend),
    );
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField), 'payer@example.eu');
    await tester.pump();

    final pay = find.text('Pay €42');
    FilledButton button() => tester.widget<FilledButton>(
      find.ancestor(of: pay, matching: find.byType(FilledButton)),
    );
    expect(button().onPressed, isNull);
    expect(backend.to('POST', '/api/payments/guest/opaque/checkout'), isEmpty);

    await _acceptTerms(tester);
    expect(button().onPressed, isNotNull);
    await tester.tap(pay);
    await tester.pumpAndSettle();

    expect(
      backend.lastTo('POST', '/api/payments/guest/opaque/checkout')!.body,
      containsPair('accept_terms', true),
    );
  });

  testWidgets('rapid Pay taps start one checkout and failure allows retry', (
    tester,
  ) async {
    final release = Completer<void>();
    var calls = 0;
    final backend = _guestBackend(
      checkout: (_) async {
        calls++;
        if (calls == 1) await release.future;
        return const FakeResponse(503, {'code': 'payment_unavailable'});
      },
    );
    await pumpApp(
      tester,
      const GuestPayScreen(token: 'opaque'),
      container: containerFor(backend),
    );
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField), 'payer@example.eu');
    await tester.pump();
    await _acceptTerms(tester);

    final pay = find.text('Pay €42');
    final action = tester
        .widget<FilledButton>(
          find.ancestor(of: pay, matching: find.byType(FilledButton)),
        )
        .onPressed!;
    action();
    action();
    for (var i = 0; i < 20 && calls == 0; i++) {
      await tester.pump(const Duration(milliseconds: 10));
    }
    expect(calls, 1);

    release.complete();
    await tester.pumpAndSettle();
    tester
        .widget<FilledButton>(
          find.ancestor(of: pay, matching: find.byType(FilledButton)),
        )
        .onPressed!();
    await tester.pumpAndSettle();
    expect(calls, 2);
  });

  testWidgets('a payment already under way is waited for, then checked again', (
    tester,
  ) async {
    // The server says a payment is under way from the refused tap on, until
    // it is over (G1).
    var underWay = false;
    final backend = _guestBackend(
      quote: (_) async =>
          _quote(checkoutState: underWay ? 'in_progress' : 'ready'),
      checkout: (_) async {
        underWay = true;
        return const FakeResponse(409, {
          'code': 'checkout_in_progress',
          'detail': 'A payment for this order is already under way.',
        });
      },
    );
    final l = lookupL(const Locale('en'));
    await pumpApp(
      tester,
      const GuestPayScreen(token: 'opaque'),
      container: containerFor(backend),
    );
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField), 'payer@example.eu');
    await tester.pump();
    await _acceptTerms(tester);

    await tester.tap(find.text('Pay €42'));
    await tester.pumpAndSettle();

    expect(find.text(l.paymentInProgressTitle), findsOneWidget);
    expect(find.text(l.paymentUnderReviewBody), findsOneWidget);
    // Pay gives way to checking again: the server would refuse it.
    expect(find.text('Pay €42'), findsNothing);
    await tester.tap(find.text(l.paymentCheckAgain));
    await tester.pumpAndSettle();
    expect(find.text(l.paymentInProgressTitle), findsOneWidget);
    expect(find.text('Pay €42'), findsNothing);

    underWay = false;
    await tester.tap(find.text(l.paymentCheckAgain));
    await tester.pumpAndSettle();
    expect(find.text(l.paymentInProgressTitle), findsNothing);
    expect(find.text('Pay €42'), findsOneWidget);
    expect(
      backend.to('POST', '/api/payments/guest/opaque/checkout'),
      hasLength(1),
    );
  });

  testWidgets('a link opened while its payment is settling offers no Pay', (
    tester,
  ) async {
    final backend = _guestBackend(
      quote: (_) async => _quote(checkoutState: 'in_progress'),
    );
    final l = lookupL(const Locale('en'));
    await pumpApp(
      tester,
      const GuestPayScreen(token: 'opaque'),
      container: containerFor(backend),
    );
    await tester.pumpAndSettle();
    expect(find.text(l.paymentInProgressTitle), findsOneWidget);
    expect(find.text('Card'), findsNothing);
    expect(find.text('Pay €42'), findsNothing);
    expect(find.text(l.paymentCheckAgain), findsOneWidget);
    expect(backend.to('POST', '/api/payments/guest/opaque/checkout'), isEmpty);
  });

  testWidgets('a refused guest tap replaces the older ready read', (
    tester,
  ) async {
    var refused = false;
    final backend = _guestBackend(
      quote: (_) => _quote(checkoutState: refused ? 'in_progress' : 'ready'),
      checkout: (_) {
        refused = true;
        return const FakeResponse(409, {'code': 'checkout_in_progress'});
      },
    );
    await pumpApp(
      tester,
      const GuestPayScreen(token: 'opaque'),
      container: containerFor(backend),
    );
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField), 'payer@example.eu');
    await _acceptTerms(tester);
    await tester.tap(find.text('Pay €42'));
    await tester.pumpAndSettle();

    final l = lookupL(const Locale('en'));
    expect(find.text(l.paymentInProgressTitle), findsOneWidget);
    expect(find.text('Pay €42'), findsNothing);
    expect(backend.to('GET', '/pay/guest/opaque'), hasLength(2));
  });

  testWidgets('guest reads answered in reverse order keep the latest state', (
    tester,
  ) async {
    final misplaced = Completer<FakeResponse>();
    final current = Completer<FakeResponse>();
    final tap = Completer<FakeResponse>();
    var reads = 0;
    final backend = _guestBackend(
      checkout: (_) => tap.future,
      quote: (request) {
        expect(request.query, {'format': 'json'});
        expect(request.headers, isNot(contains('Authorization')));
        return switch (++reads) {
          1 => _quote(),
          2 => misplaced.future,
          3 => current.future,
          _ => const FakeResponse(503, {'code': 'payment_unavailable'}),
        };
      },
    );
    final container = containerFor(backend);
    await pumpApp(
      tester,
      const GuestPayScreen(token: 'opaque'),
      container: container,
    );
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField), 'payer@example.eu');
    await _acceptTerms(tester);
    await tester.tap(find.text('Pay €42'));
    await tester.pump(const Duration(milliseconds: 50));
    container.invalidate(guestPaymentViewProvider('opaque'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    expect(reads, 2);
    tap.complete(const FakeResponse(409, {'code': 'payment_under_review'}));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    expect(reads, 3);

    final l = lookupL(const Locale('en'));
    current.complete(_quote(checkoutState: 'in_progress'));
    await tester.pumpAndSettle();
    expect(find.text(l.paymentUnderReviewBody), findsOneWidget);
    misplaced.complete(_quote());
    await tester.pumpAndSettle();
    expect(find.text(l.paymentUnderReviewBody), findsOneWidget);
    expect(find.text('Pay €42'), findsNothing);

    await tester.tap(find.text(l.paymentCheckAgain));
    await tester.pumpAndSettle();
    expect(find.text(l.paymentUnderReviewBody), findsOneWidget);
    expect(find.text(l.paymentStatusRefreshFailed), findsOneWidget);
    expect(find.text('Pay €42'), findsNothing);
  });

  for (final (state, status) in [('paid', 200), ('inactive', 404)]) {
    testWidgets('guest $state acknowledgement has no payment action', (
      tester,
    ) async {
      final backend = _guestBackend(
        quote: (_) => FakeResponse(status, {
          'checkout_state': state,
          if (status == 404) 'code': 'guest_link_invalid',
        }),
      );
      await pumpApp(
        tester,
        const GuestPayScreen(token: 'opaque'),
        container: containerFor(backend),
      );
      await tester.pumpAndSettle();
      final l = lookupL(const Locale('en'));
      expect(
        find.text(
          state == 'paid' ? l.guestPayPaidTitle : l.guestPayInvalidTitle,
        ),
        findsOneWidget,
      );
      expect(find.byType(TextFormField), findsNothing);
      expect(find.text('Card'), findsNothing);
    });
  }

  group('guest checkout email contract', () {
    test(
      'sends the trimmed payer email, the provider and the place only',
      () async {
        final backend = _guestBackend();
        final container = containerFor(backend);
        addTearDown(container.dispose);

        await container
            .read(paymentRepositoryProvider)
            .guestCheckout(
              token: 'opaque',
              provider: PaymentProviderId.stripe,
              payInEuros: false,
              email: '  payer@example.eu  ',
            );

        expect(
          backend.lastTo('POST', '/api/payments/guest/opaque/checkout')!.body,
          {
            'provider': 'stripe',
            'time_zone': 'Europe/Paris',
            'pay_in_euros': false,
            'email': 'payer@example.eu',
            'accept_terms': true,
          },
        );
      },
    );

    test(
      'does not send a blank email or grant any extra guest fields',
      () async {
        final backend = _guestBackend();
        final container = containerFor(backend);
        addTearDown(container.dispose);

        await container
            .read(paymentRepositoryProvider)
            .guestCheckout(
              token: 'opaque',
              provider: PaymentProviderId.stripe,
              payInEuros: false,
              email: '   ',
            );

        final body = backend
            .lastTo('POST', '/api/payments/guest/opaque/checkout')!
            .body;
        expect(body, {
          'provider': 'stripe',
          'time_zone': 'Europe/Paris',
          'pay_in_euros': false,
          'accept_terms': true,
        });
        expect(body.keys, containsAll(<String>['provider', 'accept_terms']));
        expect(body.keys, isNot(contains('deal_id')));
        expect(body.keys, isNot(contains('recipient')));
        expect(body.keys, isNot(contains('communication_language')));
      },
    );

    testWidgets('the payer must enter a valid receipt email before checkout', (
      tester,
    ) async {
      final backend = _guestBackend();
      final container = containerFor(backend);
      addTearDown(container.dispose);

      await pumpApp(
        tester,
        const GuestPayScreen(token: 'opaque'),
        container: container,
      );
      await tester.pumpAndSettle();

      expect(find.text('Email for your receipt'), findsOneWidget);
      expect(
        find.text('Also used if you get a refund. No account is created.'),
        findsOneWidget,
      );

      await tester.enterText(find.byType(TextFormField), 'not-an-email');
      await _acceptTerms(tester);
      await tester.enterText(find.byType(TextFormField), 'not-an-email');
      await tester.tap(find.text('Pay €42'));
      await tester.pump();

      expect(find.text('Enter a valid email address'), findsOneWidget);
      expect(
        backend.to('POST', '/api/payments/guest/opaque/checkout'),
        isEmpty,
      );
    });

    testWidgets('two usable rails require choosing one before Pay enables', (
      tester,
    ) async {
      final l = lookupL(const Locale('en'));
      final backend = _guestBackend(
        quote: (_) => const FakeResponse(200, {
          'amount_eur_cents': 4200,
          'currency': 'EUR',
          'purpose': 'deal_balance',
          'description': 'For a Wassla delivery',
          'expires_at': '2026-09-01T00:00:00Z',
          'providers': [
            {
              'provider': 'stripe',
              'available': true,
              'payment_currency': 'EUR',
              'supports_guest_payment': true,
              'unavailable_reason': '',
            },
            {
              'provider': 'chargily',
              'available': true,
              'payment_currency': 'DZD',
              'supports_guest_payment': true,
              'unavailable_reason': '',
            },
          ],
          'checkout_state': 'ready',
        }),
      );
      await pumpApp(
        tester,
        const GuestPayScreen(token: 'opaque'),
        container: containerFor(backend),
      );
      await tester.pumpAndSettle();

      expect(find.text(l.guestPayWith), findsOneWidget);
      expect(
        find.byIcon(Icons.radio_button_unchecked_rounded),
        findsNWidgets(2),
      );
      await tester.enterText(find.byType(TextFormField), 'payer@example.eu');
      await _acceptTerms(tester);
      FilledButton payButton() => tester.widget<FilledButton>(
        find.ancestor(
          of: find.text('Pay €42'),
          matching: find.byType(FilledButton),
        ),
      );
      expect(payButton().onPressed, isNull);
      await tester.tap(find.text(l.paymentProviderCard));
      await tester.pump();
      expect(payButton().onPressed, isNotNull);
    });
  });
}
