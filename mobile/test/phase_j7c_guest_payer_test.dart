/// J7C — "Someone else can pay", as the Sender and the payer experience it.
///
/// Every test drives production widgets over the fake wire, so what is being
/// checked is the contract the phone actually speaks:
///
/// * opening the sheet **reads** the link and only the very first open issues
///   one — the link a relative holds is never replaced behind the Sender;
/// * the amount on screen is the server's, and its purpose is words, not enums;
/// * Share and Copy are the only primary actions, Revoke is one step away, and
///   none of them survive into a state where they no longer make sense;
/// * the payer's email appears only when a receipt will really be sent;
/// * a guest paying moves the open sheet to "Payment received" off the live
///   event, and the fallback poll is bounded.
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shiptrip/app/app_state.dart';
import 'package:shiptrip/core/live/live_updates.dart';
import 'package:shiptrip/domain/payment.dart';
import 'package:shiptrip/features/guest/guest_pay_screen.dart';
import 'package:shiptrip/features/guest/guest_payment_sheet.dart';
import 'package:shiptrip/features/requests/checkout_section.dart';
import 'package:shiptrip/design/components/primitives.dart';
import 'package:shiptrip/l10n/app_localizations.dart';

import 'support/fake_api.dart';
import 'support/harness.dart';

const _ref = 'order_j7c';
const _linkPath = '/api/payments/orders/$_ref/guest-link';
const _revokePath = '/api/payments/orders/$_ref/guest-link/revoke';
const _orderPath = '/api/payments/orders/$_ref';
const _url = 'https://test.shiptrip.app/pay/guest/tok_j7c_abcdefghijklmnop';

Map<String, dynamic> _order({
  String status = 'pending',
  String purpose = 'deal_balance',
  int outstanding = 4250,
  int paid = 0,
  int depositCredit = 0,
  List<Map<String, dynamic>> attempts = const [],
  List<Map<String, dynamic>>? providers,
  String checkoutState = 'ready',
  String? resumeProvider,
}) => {
  'public_reference': _ref,
  'status': status,
  'purpose': purpose,
  'currency': 'EUR',
  'amount_eur_cents': outstanding + paid + depositCredit,
  'deposit_credit_eur_cents': depositCredit,
  'paid_eur_cents': paid,
  'outstanding_eur_cents': outstanding,
  'deal_id': 77,
  'attempts': attempts,
  'refunds': const <Map<String, dynamic>>[],
  'providers': providers ?? const <Map<String, dynamic>>[],
  'checkout_state': checkoutState,
  'resume_provider': resumeProvider,
};

Map<String, dynamic> _link(
  String state, {
  bool shown = true,
  bool inProgress = false,
  bool canCreate = true,
  bool? canRevoke,
  int amount = 4250,
  bool reused = false,
}) {
  final live = state == 'active';
  return {
    'state': state,
    'token': live && shown ? 'tok_j7c_abcdefghijklmnop' : null,
    'payment_link': live && shown ? _url : null,
    'expires_at': live || state == 'expired' ? '2026-09-21T12:00:00Z' : null,
    'amount_eur_cents': amount,
    'currency': 'EUR',
    'purpose': 'deal_balance',
    'communication_language': 'en',
    'checkout_in_progress': inProgress,
    'can_create': canCreate && !inProgress && state != 'paid',
    'can_revoke': canRevoke ?? (live && !inProgress),
    'reused': reused,
    'reissued': false,
  };
}

/// A backend whose link state moves the way the server's does.
class _Server {
  _Server({
    Map<String, dynamic>? link,
    Map<String, dynamic>? order,
    this.createResponse,
    this.revokeResponse,
  }) : link = link ?? _link('none'),
       order = order ?? _order() {
    backend
      ..handle('GET', _linkPath, (_) => FakeResponse(200, this.link))
      ..handle('POST', _linkPath, (_) {
        final response = createResponse;
        if (response != null) return response;
        final wasActive = this.link['state'] == 'active';
        this.link = _link('active', reused: wasActive);
        return FakeResponse(wasActive ? 200 : 201, this.link);
      })
      ..handle('POST', _revokePath, (_) {
        final response = revokeResponse;
        if (response != null) return response;
        this.link = _link('revoked');
        return FakeResponse(200, {'revoked': 1, ...this.link});
      })
      ..handle('GET', _orderPath, (_) => FakeResponse(200, this.order));
  }

  final backend = FakeBackend();
  Map<String, dynamic> link;
  Map<String, dynamic> order;
  FakeResponse? createResponse;
  FakeResponse? revokeResponse;

  int get creates => backend.to('POST', _linkPath).length;
  int get linkReads => backend.to('GET', _linkPath).length;
  int get orderReads => backend.to('GET', _orderPath).length;
}

Future<L> _pumpSheet(
  WidgetTester tester,
  _Server server, {
  Map<String, dynamic>? order,
  Locale locale = const Locale('en'),
  DeviceProfile device = DeviceProfile.android,
  VoidCallback? onSettled,
  ProviderContainer? container,
}) async {
  await pumpApp(
    tester,
    Scaffold(
      body: GuestPaymentSheet(
        order: PaymentOrder.fromJson(order ?? server.order),
        onSettled: onSettled,
      ),
    ),
    container: container ?? containerFor(server.backend),
    locale: locale,
    device: device,
  );
  await tester.pumpAndSettle();
  return L.of(tester.element(find.byType(GuestPaymentSheet)));
}

/// Captures what reached the platform: clipboard writes and share calls.
class _Platform {
  _Platform(WidgetTester tester) {
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') {
        clipboard = (call.arguments as Map)['text'] as String?;
      }
      return null;
    });
    messenger.setMockMethodCallHandler(_shareChannel, (call) async {
      shares.add(Map<String, dynamic>.from(call.arguments as Map));
      return 'dev.fluttercommunity.plus/share/success';
    });
    addTearDown(() {
      messenger.setMockMethodCallHandler(SystemChannels.platform, null);
      messenger.setMockMethodCallHandler(_shareChannel, null);
    });
  }

  static const _shareChannel = MethodChannel('dev.fluttercommunity.plus/share');
  String? clipboard;
  final shares = <Map<String, dynamic>>[];
}

void main() {
  // -------------------------------------------------------------------------
  // Link creation and reuse
  // -------------------------------------------------------------------------

  group('link creation', () {
    testWidgets('the first open creates the link, once', (tester) async {
      final server = _Server();
      final l = await _pumpSheet(tester, server);

      expect(server.linkReads, 1);
      expect(server.creates, 1);
      expect(find.text(l.guestShareAction), findsOneWidget);
      expect(find.byTooltip(l.guestCopyAction), findsOneWidget);
      expect(find.text(l.guestTrustHint), findsOneWidget);
    });

    testWidgets('reopening reuses the live link and issues nothing', (
      tester,
    ) async {
      final server = _Server(link: _link('active'));
      final l = await _pumpSheet(tester, server);

      expect(server.creates, 0, reason: 'opening must never replace a link');
      expect(find.text(l.guestShareAction), findsOneWidget);
      // The same link, recognisable, without its scheme.
      expect(
        find.text('test.shiptrip.app/pay/guest/tok_j7c_abcdefghijklmnop'),
        findsOneWidget,
      );
    });

    testWidgets('the amount is the server figure, headed by its purpose', (
      tester,
    ) async {
      // The order the sheet was opened on says 35.00; the link read says 42.50.
      // The server's latest statement wins, and nothing is recomputed.
      final server = _Server(link: _link('active', amount: 4250));
      final l = await _pumpSheet(
        tester,
        server,
        order: _order(outstanding: 3500),
      );

      expect(find.text('€42.50'), findsOneWidget);
      expect(find.text('€35'), findsNothing);
      expect(find.text(l.guestHeroLabel), findsOneWidget);
      expect(find.textContaining('deal_balance'), findsNothing);
    });

    testWidgets('a balance after a deposit is named the remaining payment', (
      tester,
    ) async {
      final server = _Server(
        link: _link('active'),
        order: _order(depositCredit: 500),
      );
      final l = await _pumpSheet(tester, server);
      expect(find.text(l.guestPurposeRemaining), findsOneWidget);
    });

    testWidgets('a deposit is named a deposit', (tester) async {
      final server = _Server(
        link: _link('active'),
        order: _order(purpose: 'posting_deposit', outstanding: 500),
      );
      final l = await _pumpSheet(tester, server);
      expect(find.text(l.guestPurposeDeposit), findsOneWidget);
    });

    testWidgets(
      'a link that cannot be shown again is replaced only on request',
      (tester) async {
        final server = _Server(link: _link('active', shown: false));
        final l = await _pumpSheet(tester, server);

        expect(server.creates, 0);
        expect(find.text(l.guestStatusHidden), findsOneWidget);
        expect(find.text(l.guestShareAction), findsNothing);

        await tester.tap(find.text(l.guestCreateNewAction));
        await tester.pumpAndSettle();
        expect(server.creates, 1);
        expect(find.text(l.guestShareAction), findsOneWidget);
      },
    );
  });

  // -------------------------------------------------------------------------
  // Email
  // -------------------------------------------------------------------------

  group('email', () {
    testWidgets('the Sender is never asked for an email', (tester) async {
      final server = _Server(link: _link('active'));
      await _pumpSheet(tester, server);
      expect(find.byType(TextField), findsNothing);
      expect(find.byType(TextFormField), findsNothing);
    });

    FakeBackend payerBackend({required bool receipts}) => FakeBackend()
      ..on(
        'GET',
        '/pay/guest/opaque',
        FakeResponse(200, {
          'amount_eur_cents': 4200,
          'currency': 'EUR',
          'purpose': 'deal_balance',
          'description': 'Wassla delivery payment',
          'expires_at': '2026-09-21T12:00:00Z',
          'receipt_email_required': receipts,
          'providers': [
            {
              'provider': 'stripe',
              'available': true,
              'payment_currency': 'EUR',
              'settlement_currency': 'EUR',
              'settlement_amount_minor': 4200,
              'settlement_amount_exponent': 2,
              'supports_guest_payment': true,
              'unavailable_reason': '',
            },
          ],
        }),
      )
      ..on(
        'POST',
        '/api/payments/guest/opaque/checkout',
        const FakeResponse(201, {
          'checkout_url': 'https://checkout.example/session',
          'provider': 'stripe',
          'payment_currency': 'EUR',
          'amount_eur_cents': 4200,
        }),
      );

    testWidgets('with receipts off the payer is not asked and none is sent', (
      tester,
    ) async {
      final backend = payerBackend(receipts: false);
      await pumpApp(
        tester,
        const GuestPayScreen(token: 'opaque'),
        container: containerFor(backend),
      );
      await tester.pumpAndSettle();
      final l = L.of(tester.element(find.byType(GuestPayScreen)));

      expect(find.byType(TextFormField), findsNothing);
      expect(find.text(l.guestPayPayerEmail), findsNothing);
      // The amount leads, and says what it is for in words.
      expect(find.text(l.guestPayPurposeDelivery), findsOneWidget);
      expect(find.text(l.guestPayHandoff), findsOneWidget);
      // One usable rail is already chosen, shown as a plain row without a radio mark.
      expect(find.text(l.paymentProviderCard), findsOneWidget);
      expect(find.byIcon(Icons.radio_button_checked_rounded), findsNothing);
      expect(find.byIcon(Icons.radio_button_unchecked_rounded), findsNothing);
      // Pay is refused until the required Terms box is ticked.
      final terms = find.byType(Checkbox);
      if (terms.evaluate().isEmpty) {
        await tester.scrollUntilVisible(
          terms,
          200,
          scrollable: find.byType(Scrollable).first,
        );
      }
      await tester.ensureVisible(terms);
      await tester.pump();
      await tester.tap(terms);
      await tester.pump();
      await tester.tap(find.byType(FilledButton));
      for (var i = 0; i < 5; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
      // The test host has no browser to hand off to; the request is the point.
      tester.takeException();
      final sent = backend.lastTo(
        'POST',
        '/api/payments/guest/opaque/checkout',
      );
      expect(sent, isNotNull);
      expect(sent!.body.containsKey('email'), isFalse);
    });

    testWidgets('with receipts on the field is labelled and explained', (
      tester,
    ) async {
      final backend = payerBackend(receipts: true);
      await pumpApp(
        tester,
        const GuestPayScreen(token: 'opaque'),
        container: containerFor(backend),
      );
      await tester.pumpAndSettle();
      final l = L.of(tester.element(find.byType(GuestPayScreen)));

      expect(find.text(l.guestPayPayerEmail), findsOneWidget);
      expect(find.text(l.guestPayPayerEmailHelp), findsOneWidget);
      // The amount comes before the field, not after it.
      final amountY = tester.getTopLeft(find.text('€42').first).dy;
      final fieldY = tester.getTopLeft(find.byType(TextFormField)).dy;
      expect(amountY, lessThan(fieldY));
    });
  });

  // -------------------------------------------------------------------------
  // Actions
  // -------------------------------------------------------------------------

  group('actions', () {
    testWidgets('copy confirms in place, without a dialog', (tester) async {
      final platform = _Platform(tester);
      final server = _Server(link: _link('active'));
      final l = await _pumpSheet(tester, server);

      await tester.tap(find.byTooltip(l.guestCopyAction));
      await tester.pump();

      expect(platform.clipboard, _url);
      expect(find.text(l.guestLinkCopied), findsOneWidget);
      expect(find.byIcon(Icons.check_rounded), findsOneWidget);
      expect(find.byType(AlertDialog), findsNothing);

      await tester.pump(const Duration(seconds: 3));
      expect(find.byTooltip(l.guestCopyAction), findsOneWidget);
    });

    testWidgets('share hands the phone a message with the link and amount', (
      tester,
    ) async {
      final platform = _Platform(tester);
      final server = _Server(link: _link('active'));
      final l = await _pumpSheet(tester, server);

      await tester.tap(find.text(l.guestShareAction));
      await tester.pumpAndSettle();

      expect(platform.shares, hasLength(1));
      final shared = platform.shares.single;
      expect(shared['text'], contains(_url));
      expect(shared['text'], contains('€42.50'));
      expect(shared['subject'], l.guestShareSubject);
      expect(server.creates, 0);
    });

    testWidgets('turn off and make new link sit as rows and ask first', (
      tester,
    ) async {
      final server = _Server(link: _link('active'));
      final l = await _pumpSheet(tester, server);

      expect(find.text(l.guestNewLinkRow), findsOneWidget);
      expect(find.text(l.guestRevokeAction), findsOneWidget);
      await tester.tap(find.text(l.guestRevokeAction));
      await tester.pumpAndSettle();

      expect(find.text(l.guestRevokeConfirmTitle), findsOneWidget);
      await tester.tap(find.text(l.guestRevokeKeep));
      await tester.pumpAndSettle();
      expect(server.backend.to('POST', _revokePath), isEmpty);

      await tester.tap(find.text(l.guestRevokeAction));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(TextButton, l.guestRevokeAction));
      await tester.pumpAndSettle();

      expect(server.backend.to('POST', _revokePath), hasLength(1));
      expect(find.text(l.guestStatusRevoked), findsOneWidget);
      expect(find.text(l.guestShareAction), findsNothing);
      expect(find.byTooltip(l.guestCopyAction), findsNothing);
      expect(find.text(l.guestRevokeAction), findsNothing);
      expect(find.text(l.guestCreateNewAction), findsOneWidget);
    });

    testWidgets('making a new link asks first before replacing the live one', (
      tester,
    ) async {
      final server = _Server(link: _link('active'));
      final l = await _pumpSheet(tester, server);

      await tester.tap(find.text(l.guestNewLinkRow));
      await tester.pumpAndSettle();
      expect(find.text(l.guestNewLinkConfirmTitle), findsOneWidget);
      await tester.tap(find.text(l.guestRevokeKeep));
      await tester.pumpAndSettle();
      expect(server.creates, 0);

      await tester.tap(find.text(l.guestNewLinkRow));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(TextButton, l.guestNewLinkRow));
      await tester.pumpAndSettle();
      expect(server.creates, 1);
    });

    testWidgets('a refused revoke says why in words', (tester) async {
      final server = _Server(
        link: _link('active'),
        revokeResponse: const FakeResponse(409, {
          'code': 'guest_checkout_in_progress',
          'detail': 'Someone is paying with this link right now.',
        }),
      );
      final l = await _pumpSheet(tester, server);
      server.link = _link('active', inProgress: true);

      await tester.tap(find.text(l.guestRevokeAction));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(TextButton, l.guestRevokeAction));
      await tester.pumpAndSettle();

      expect(find.text(l.guestErrorRevokeBusy), findsOneWidget);
      expect(find.textContaining('guest_checkout'), findsNothing);
      // The re-read shows who is holding it up.
      expect(find.text(l.guestStatusPaying), findsOneWidget);
    });
  });

  // -------------------------------------------------------------------------
  // States
  // -------------------------------------------------------------------------

  group('states', () {
    testWidgets('active: ready, with its expiry', (tester) async {
      final server = _Server(link: _link('active'));
      final l = await _pumpSheet(tester, server);
      expect(find.text(l.guestTrustHint), findsOneWidget);
      expect(
        find.textContaining(l.guestWorksUntil('').trim().replaceAll('.', '')),
        findsOneWidget,
      );
    });

    testWidgets('checkout in progress: no sharing, no revoking', (
      tester,
    ) async {
      final server = _Server(link: _link('active', inProgress: true));
      final l = await _pumpSheet(tester, server);
      expect(find.text(l.guestStatusPaying), findsOneWidget);
      expect(find.text(l.guestStatusPayingBody), findsOneWidget);
      expect(find.text(l.guestShareAction), findsNothing);
      expect(find.byTooltip(l.guestCopyAction), findsNothing);
      expect(find.text(l.guestRevokeAction), findsNothing);
    });

    testWidgets('expired: said plainly, renewed only on request', (
      tester,
    ) async {
      final server = _Server(link: _link('expired'));
      final l = await _pumpSheet(tester, server);

      expect(server.creates, 0);
      expect(find.text(l.guestStatusExpired), findsOneWidget);
      expect(find.text(l.guestShareAction), findsNothing);

      await tester.tap(find.text(l.guestCreateNewAction));
      await tester.pumpAndSettle();
      expect(server.creates, 1);
      expect(find.text(l.guestTrustHint), findsOneWidget);
    });

    testWidgets('revoked: no longer active, renewable', (tester) async {
      final server = _Server(link: _link('revoked'));
      final l = await _pumpSheet(tester, server);
      expect(find.text(l.guestStatusRevoked), findsOneWidget);
      expect(find.text(l.guestCreateNewAction), findsOneWidget);
      expect(server.creates, 0);
    });

    testWidgets('paid: a result, nothing left to share', (tester) async {
      final server = _Server(
        link: _link('paid', canCreate: false),
        order: _order(status: 'paid', outstanding: 0, paid: 4250),
      );
      final l = await _pumpSheet(tester, server, order: _order());

      expect(find.text(l.guestPaidTitle), findsOneWidget);
      expect(find.text(l.guestPaidBody('€42.50')), findsOneWidget);
      for (final gone in [
        l.guestShareAction,
        l.guestCopyAction,
        l.guestRevokeAction,
        l.guestCreateNewAction,
      ]) {
        expect(find.text(gone), findsNothing);
      }
      expect(find.text(l.actionContinue), findsOneWidget);
    });

    testWidgets('already paid when creating: shows the result, not an error', (
      tester,
    ) async {
      final server = _Server(
        createResponse: const FakeResponse(409, {
          'code': 'nothing_outstanding',
          'detail': 'This order has nothing left to collect.',
        }),
        order: _order(status: 'paid', outstanding: 0, paid: 4250),
      );
      final l = await _pumpSheet(tester, server, order: _order());
      expect(find.text(l.guestPaidTitle), findsOneWidget);
      expect(find.textContaining('nothing left'), findsNothing);
    });

    testWidgets('a busy link on create is explained in words', (tester) async {
      final server = _Server(
        link: _link('expired'),
        createResponse: const FakeResponse(409, {
          'code': 'guest_checkout_in_progress',
          'detail': 'Someone is paying with the current link right now.',
        }),
      );
      final l = await _pumpSheet(tester, server);
      await tester.tap(find.text(l.guestCreateNewAction));
      await tester.pumpAndSettle();
      expect(find.text(l.guestErrorBusy), findsOneWidget);
    });

    testWidgets('a network failure offers a retry that recovers', (
      tester,
    ) async {
      final server = _Server(link: _link('active'));
      var fail = true;
      server.backend.handle(
        'GET',
        _linkPath,
        (_) => fail
            ? const FakeResponse(503, {'code': 'service_unavailable'})
            : FakeResponse(200, server.link),
      );
      final l = await _pumpSheet(tester, server);

      expect(find.text(l.guestErrorLoad), findsOneWidget);
      expect(find.text(l.guestShareAction), findsNothing);
      fail = false;
      await tester.tap(find.text(l.actionRetry));
      await tester.pumpAndSettle();
      expect(find.text(l.guestShareAction), findsOneWidget);
    });
  });

  // -------------------------------------------------------------------------
  // Realtime
  // -------------------------------------------------------------------------

  group('realtime', () {
    testWidgets('a guest paying moves the open sheet to Payment received', (
      tester,
    ) async {
      var settled = 0;
      final server = _Server(link: _link('active'));
      final container = containerFor(server.backend);
      final l = await _pumpSheet(
        tester,
        server,
        container: container,
        onSettled: () => settled++,
      );

      server.order = _order(status: 'paid', outstanding: 0, paid: 4250);
      server.link = _link('paid', canCreate: false);
      container.read(liveUpdatesProvider)
        ..bindAccount(42)
        ..ingest({
          'event_id': 'j7c-guest-paid',
          'type': 'payment.captured',
          'payload': {'deal_id': 77},
        }, source: LiveEventSource.websocket);
      await tester.pump(const Duration(milliseconds: 200));
      await tester.pumpAndSettle();

      expect(find.text(l.guestPaidTitle), findsOneWidget);
      expect(find.text(l.guestShareAction), findsNothing);
      expect(settled, 1);

      // Nothing keeps reading a settled order.
      final reads = server.orderReads;
      await tester.pump(const Duration(minutes: 2));
      expect(server.orderReads, reads);
      expect(settled, 1);
    });

    testWidgets('the fallback poll backs off and then stops', (tester) async {
      final server = _Server(link: _link('active'));
      await _pumpSheet(tester, server);

      // Eleven minutes of an unpaid order with the socket silent.
      for (var i = 0; i < 44; i++) {
        await tester.pump(const Duration(seconds: 15));
      }
      final withinBudget = server.orderReads;
      // 3+3+5+5+10 s, then every 20 s: about 33 reads across ten minutes —
      // never one a second.
      expect(withinBudget, lessThanOrEqualTo(36));
      expect(withinBudget, greaterThan(5));

      for (var i = 0; i < 40; i++) {
        await tester.pump(const Duration(seconds: 15));
      }
      expect(server.orderReads, withinBudget, reason: 'budget spent: stop');
    });

    testWidgets('no link that could be paid, no polling at all', (
      tester,
    ) async {
      final server = _Server(link: _link('expired'));
      await _pumpSheet(tester, server);
      for (var i = 0; i < 10; i++) {
        await tester.pump(const Duration(seconds: 30));
      }
      expect(server.orderReads, 1, reason: 'the initial read only');
    });
  });

  // -------------------------------------------------------------------------
  // The entry point
  // -------------------------------------------------------------------------

  group('entry point', () {
    Map<String, dynamic> rail(String provider, {required bool guest}) => {
      'provider': provider,
      'available': true,
      'payment_currency': provider == 'stripe' ? 'EUR' : 'DZD',
      'settlement_currency': provider == 'stripe' ? 'EUR' : 'DZD',
      'supports_guest_payment': guest,
      'unavailable_reason': '',
      'canonical_currency': 'EUR',
      'canonical_amount_eur_cents': 4250,
      'settlement_amount_minor': provider == 'stripe' ? 4250 : 6375,
      'settlement_amount_exponent': provider == 'stripe' ? 2 : 0,
    };

    FakeBackend providersBackend() => FakeBackend()
      ..on(
        'GET',
        '/api/payments/providers',
        FakeResponse(200, {
          'timing_mode': 'posting_deposit',
          'canonical_currency': 'EUR',
          'providers': [
            rail('stripe', guest: true),
            rail('chargily', guest: false),
          ],
        }),
      )
      ..on('GET', _linkPath, FakeResponse(200, _link('none')));

    testWidgets('C1 displays the reason for an empty order rail list', (
      tester,
    ) async {
      final backend = providersBackend()
        ..on(
          'GET',
          _orderPath,
          FakeResponse(200, {
            ..._order(),
            'payment_options_reason': 'payout_preference_required',
          }),
        );
      await pumpApp(
        tester,
        Scaffold(
          body: CheckoutSection(orderReference: _ref, onSettled: () {}),
        ),
        container: containerFor(backend),
      );
      await tester.pumpAndSettle();
      expect(
        find.text(
          'Payment can begin once the traveler chooses a payout currency.',
        ),
        findsOneWidget,
      );
      expect(find.text('Card, in euros'), findsNothing);
      expect(backend.to('GET', '/api/payments/providers'), isEmpty);
    });

    testWidgets(
      'C1 requires the guest link gate even with a guest-capable rail',
      (tester) async {
        final backend = providersBackend()
          ..on(
            'GET',
            _orderPath,
            FakeResponse(200, _order(providers: [rail('stripe', guest: true)])),
          )
          ..on(
            'GET',
            _linkPath,
            FakeResponse(200, _link('none', canCreate: false)),
          );
        await pumpApp(
          tester,
          Scaffold(
            body: CheckoutSection(orderReference: _ref, onSettled: () {}),
          ),
          container: containerFor(backend),
        );
        await tester.pumpAndSettle();
        final l = L.of(tester.element(find.byType(CheckoutSection)));
        expect(find.text(l.guestPaymentTitle), findsNothing);
        expect(backend.to('GET', _linkPath), hasLength(1));
        expect(backend.to('POST', _linkPath), isEmpty);
      },
    );

    testWidgets('C1 keeps an existing link manageable without a guest rail', (
      tester,
    ) async {
      final server = _Server(
        order: _order(providers: [rail('chargily', guest: false)]),
        link: _link('active', canCreate: false),
      );
      await pumpApp(
        tester,
        Scaffold(
          body: CheckoutSection(orderReference: _ref, onSettled: () {}),
        ),
        container: containerFor(server.backend),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Manage payment link'));
      await tester.pumpAndSettle();
      final l = L.of(tester.element(find.byType(GuestPaymentSheet)));
      expect(find.text(l.guestShareAction), findsNothing);
      expect(find.byTooltip(l.guestCopyAction), findsNothing);
      expect(find.text(l.guestRevokeAction), findsOneWidget);
      expect(server.creates, 0);
    });

    testWidgets(
      'C1 resumes through checkout and a currency refusal clears stale rails',
      (tester) async {
        var refused = false;
        final initial = _order(
          checkoutState: 'resumable',
          resumeProvider: 'stripe',
          providers: [rail('stripe', guest: true)],
          attempts: [
            {
              'provider': 'stripe',
              'status': 'checkout_pending',
              'checkout_url': 'https://checkout.stripe.com/stale-fixture',
            },
          ],
        );
        final backend = providersBackend()
          ..handle(
            'GET',
            _orderPath,
            (_) => FakeResponse(
              200,
              refused
                  ? {
                      ..._order(),
                      'payment_options_reason': 'payment_currency_not_accepted',
                    }
                  : initial,
            ),
          )
          ..handle('POST', '$_orderPath/checkout', (request) {
            expect(request.body, {
              'provider': 'stripe',
              'time_zone': 'Europe/Paris',
              'pay_in_euros': true,
            });
            refused = true;
            return const FakeResponse(409, {
              'code': 'payment_currency_not_accepted',
            });
          })
          ..handle(
            'GET',
            _linkPath,
            (_) => FakeResponse(200, _link('none', canCreate: !refused)),
          );
        await pumpApp(
          tester,
          Scaffold(
            body: SingleChildScrollView(
              child: CheckoutSection(orderReference: _ref, onSettled: () {}),
            ),
          ),
          container: containerFor(backend),
        );
        await tester.pumpAndSettle();
        final l = lookupL(const Locale('en'));
        expect(
          PaymentOrder.fromJson(initial).latestAttempt?.checkoutUrl,
          isNull,
        );
        await tester.tap(find.text(l.paymentContinueAction));
        await tester.pumpAndSettle();
        expect(backend.to('POST', '$_orderPath/checkout'), hasLength(1));
        expect(backend.to('GET', _orderPath), hasLength(2));
        expect(find.text(l.paymentContinueAction), findsNothing);
        expect(find.text(l.guestPaymentTitle), findsNothing);
        expect(find.text(l.paymentCurrencyNotAccepted), findsWidgets);
        expect(backend.to('GET', '/api/payments/providers'), isEmpty);
      },
    );

    testWidgets('a quiet secondary action, whichever rail is selected', (
      tester,
    ) async {
      final order = _order(
        providers: [
          rail('chargily', guest: false),
          rail('stripe', guest: true),
        ],
      );
      await pumpApp(
        tester,
        Scaffold(
          body: SingleChildScrollView(
            child: CheckoutSection(orderReference: _ref, onSettled: () {}),
          ),
        ),
        container: containerFor(
          providersBackend()..on('GET', _orderPath, FakeResponse(200, order)),
        ),
      );
      await tester.pumpAndSettle();
      final l = L.of(tester.element(find.byType(CheckoutSection)));

      // Chargily is listed first and so selected, and takes no guest payment;
      // Stripe does, and that is what the guest will use.
      final entry = find.widgetWithText(AppRow, l.guestPaymentTitle);
      expect(entry, findsOneWidget);
      expect(
        find.widgetWithText(FilledButton, l.guestPaymentTitle),
        findsNothing,
      );
    });

    testWidgets(
      'while a guest pays, the Sender is not sent into their checkout',
      (tester) async {
        final order = _order(
          attempts: [
            {
              'id': 9,
              'provider': 'stripe',
              'status': 'checkout_pending',
              'amount_eur_cents': 4250,
              'payment_currency': 'EUR',
              'provider_amount_minor': 4250,
              'provider_amount_exponent': 2,
              'checkout_url': 'https://checkout.stripe.com/guest-session',
              'is_guest_payment': true,
              'expires_at': '2099-01-01T00:00:00Z',
            },
          ],
          providers: [rail('stripe', guest: true)],
          checkoutState: 'guest_paying',
        );
        await pumpApp(
          tester,
          Scaffold(
            body: SingleChildScrollView(
              child: CheckoutSection(orderReference: _ref, onSettled: () {}),
            ),
          ),
          container: containerFor(
            providersBackend()..on('GET', _orderPath, FakeResponse(200, order)),
          ),
        );
        await tester.pumpAndSettle();
        final l = L.of(tester.element(find.byType(CheckoutSection)));

        expect(find.text(l.guestPayingNowTitle), findsOneWidget);
        expect(find.text(l.paymentContinueAction), findsNothing);
      },
    );

    // G1: a payment made and settling (a delayed method) is ended only by its
    // own outcome. The server refuses every new checkout until then, so the
    // screen opened afresh offers a way to check, never a way to pay.
    for (final (who, guest, expiresAt) in const [
      ('the Sender', false, '2099-01-01T00:00:00Z'),
      ('a guest', true, '2000-01-01T00:00:00Z'),
    ]) {
      testWidgets(
        '$who paying by a delayed method is waited for, not offered Pay',
        (tester) async {
          final order = _order(
            attempts: [
              {
                'id': 9,
                'provider': 'stripe',
                'status': 'processing',
                'amount_eur_cents': 4250,
                'payment_currency': 'EUR',
                'provider_amount_minor': 4250,
                'provider_amount_exponent': 2,
                'is_guest_payment': guest,
                // Settling outlives the attempt's own expiry.
                'expires_at': expiresAt,
              },
            ],
            providers: [rail('stripe', guest: true)],
            checkoutState: guest ? 'guest_paying' : 'settling',
          );
          await pumpApp(
            tester,
            Scaffold(
              body: SingleChildScrollView(
                child: CheckoutSection(orderReference: _ref, onSettled: () {}),
              ),
            ),
            container: containerFor(
              providersBackend()
                ..on('GET', _orderPath, FakeResponse(200, order)),
            ),
          );
          await tester.pumpAndSettle();
          final l = L.of(tester.element(find.byType(CheckoutSection)));

          expect(
            find.text(
              guest ? l.guestPayingNowTitle : l.payResultStillCheckingTitle,
            ),
            findsOneWidget,
          );
          expect(find.text(l.paymentCheckAgain), findsOneWidget);
          expect(find.bySemanticsLabel(l.paymentChooseProvider), findsNothing);
          expect(find.byIcon(Icons.lock_rounded), findsNothing);
          expect(find.text(l.paymentContinueAction), findsNothing);
        },
      );
    }

    // G1: what the Sender is offered is the server's word on the next tap,
    // never the client's reading of an attempt. Their own open checkout on a
    // rail switched off since is not offered again, and while a checkout is
    // being opened nothing is offered but a way to check.
    Map<String, dynamic> ownCheckout() => {
      'id': 9,
      'provider': 'chargily',
      'status': 'checkout_pending',
      'amount_eur_cents': 4250,
      'payment_currency': 'DZD',
      'provider_amount_minor': 6375,
      'provider_amount_exponent': 0,
      'is_guest_payment': false,
      'expires_at': '2099-01-01T00:00:00Z',
    };

    Future<L> pumpSection(
      WidgetTester tester,
      Map<String, dynamic> order,
    ) async {
      await pumpApp(
        tester,
        Scaffold(
          body: SingleChildScrollView(
            child: CheckoutSection(orderReference: _ref, onSettled: () {}),
          ),
        ),
        container: containerFor(
          providersBackend()..on('GET', _orderPath, FakeResponse(200, order)),
        ),
      );
      await tester.pumpAndSettle();
      return L.of(tester.element(find.byType(CheckoutSection)));
    }

    testWidgets('an open checkout on a rail switched off is not continued', (
      tester,
    ) async {
      final l = await pumpSection(
        tester,
        _order(
          attempts: [ownCheckout()],
          providers: [
            {...rail('chargily', guest: false), 'available': false},
            rail('stripe', guest: true),
          ],
        ),
      );

      expect(find.text(l.paymentContinueAction), findsNothing);
      expect(find.bySemanticsLabel(l.paymentChooseProvider), findsOneWidget);
    });

    testWidgets('a checkout being opened is waited for, not continued', (
      tester,
    ) async {
      final l = await pumpSection(
        tester,
        _order(
          attempts: [
            {...ownCheckout(), 'status': 'created'},
          ],
          providers: [rail('stripe', guest: true)],
          checkoutState: 'in_progress',
        ),
      );

      expect(find.text(l.paymentInProgressTitle), findsOneWidget);
      expect(find.text(l.paymentCheckAgain), findsOneWidget);
      expect(find.text(l.paymentContinueAction), findsNothing);
      expect(find.bySemanticsLabel(l.paymentChooseProvider), findsNothing);
    });

    testWidgets('the Sender\'s own open checkout is continued', (tester) async {
      final l = await pumpSection(
        tester,
        _order(
          attempts: [ownCheckout()],
          providers: [rail('chargily', guest: false)],
          checkoutState: 'resumable',
          resumeProvider: 'chargily',
        ),
      );

      expect(find.text(l.paymentContinueAction), findsOneWidget);
      expect(find.bySemanticsLabel(l.paymentChooseProvider), findsNothing);
    });

    // A posting deposit's summary carries no attempt history: "continue"
    // opens the rail the server names, not whatever the history would say.
    testWidgets('a summary with no history continues on the rail it names', (
      tester,
    ) async {
      var tapped = false;
      final backend = providersBackend()
        ..handle('POST', '/api/payments/orders/$_ref/checkout', (_) {
          tapped = true;
          return const FakeResponse(409, {
            'code': 'checkout_in_progress',
            'detail': 'A payment for this order is already under way.',
          });
        })
        ..handle(
          'GET',
          _orderPath,
          (_) => FakeResponse(
            200,
            _order(
              purpose: 'posting_deposit',
              outstanding: 500,
              providers: [rail('stripe', guest: false)],
              checkoutState: tapped ? 'in_progress' : 'resumable',
              resumeProvider: tapped ? null : 'stripe',
            ),
          ),
        );
      await pumpApp(
        tester,
        Scaffold(
          body: SingleChildScrollView(
            child: CheckoutSection(orderReference: _ref, onSettled: () {}),
          ),
        ),
        container: containerFor(backend),
      );
      await tester.pumpAndSettle();
      final l = L.of(tester.element(find.byType(CheckoutSection)));

      expect(find.text(l.paymentContinueAction), findsOneWidget);
      expect(find.bySemanticsLabel(l.paymentChooseProvider), findsNothing);

      await tester.tap(find.text(l.paymentContinueAction));
      await tester.pumpAndSettle();
      final sent = backend.to('POST', '/api/payments/orders/$_ref/checkout');
      expect(sent, hasLength(1));
      expect((sent.single.body as Map)['provider'], 'stripe');
    });

    // The rail can be switched off while the screen is open. The refusal
    // re-reads the order, so "continue" is not offered on it again.
    testWidgets(
      'a rail refused while the screen is open is not offered again',
      (tester) async {
        var tapped = false;
        final backend = providersBackend()
          ..handle('POST', '/api/payments/orders/$_ref/checkout', (_) {
            tapped = true;
            return const FakeResponse(503, {
              'code': 'provider_disabled',
              'detail': 'This payment method is not available.',
            });
          })
          ..handle(
            'GET',
            _orderPath,
            (_) => FakeResponse(
              200,
              _order(
                attempts: [ownCheckout()],
                providers: [
                  {...rail('chargily', guest: false), 'available': !tapped},
                  rail('stripe', guest: true),
                ],
                checkoutState: tapped ? 'ready' : 'resumable',
                resumeProvider: tapped ? null : 'chargily',
              ),
            ),
          );
        await pumpApp(
          tester,
          Scaffold(
            body: SingleChildScrollView(
              child: CheckoutSection(orderReference: _ref, onSettled: () {}),
            ),
          ),
          container: containerFor(backend),
        );
        await tester.pumpAndSettle();
        final l = L.of(tester.element(find.byType(CheckoutSection)));
        expect(find.text(l.paymentContinueAction), findsOneWidget);

        await tester.tap(find.text(l.paymentContinueAction));
        await tester.pumpAndSettle();

        expect(backend.to('GET', _orderPath), hasLength(2));
        expect(find.text(l.paymentContinueAction), findsNothing);
        expect(find.bySemanticsLabel(l.paymentChooseProvider), findsOneWidget);
      },
    );

    testWidgets('an older owner read cannot re-enable a refused rail', (
      tester,
    ) async {
      final ready = _order(
        providers: [rail('chargily', guest: false)],
        checkoutState: 'resumable',
        resumeProvider: 'chargily',
      );
      final blocked = _order(checkoutState: 'in_progress');
      final oldRead = Completer<Map<String, dynamic>>();
      final backend = providersBackend()
        ..on('GET', _orderPath, FakeResponse(200, ready))
        ..handle('POST', '/api/payments/orders/$_ref/checkout', (_) {
          return const FakeResponse(409, {'code': 'checkout_in_progress'});
        });
      final shownOrder = ValueNotifier(PaymentOrder.fromJson(ready));
      addTearDown(shownOrder.dispose);
      unawaited(
        oldRead.future.then(
          (json) => shownOrder.value = PaymentOrder.fromJson(json),
        ),
      );
      await pumpApp(
        tester,
        Scaffold(
          body: SingleChildScrollView(
            child: ValueListenableBuilder(
              valueListenable: shownOrder,
              builder: (_, order, _) => CheckoutSection(
                orderReference: order.publicReference,
                onSettled: () {},
              ),
            ),
          ),
        ),
        container: containerFor(backend),
      );
      await tester.pumpAndSettle();
      final l = L.of(tester.element(find.byType(CheckoutSection)));
      backend.on('GET', _orderPath, FakeResponse(200, blocked));
      await tester.tap(find.text(l.paymentContinueAction));
      await tester.pumpAndSettle();
      expect(find.text(l.paymentContinueAction), findsNothing);

      oldRead.complete(ready);
      await tester.pumpAndSettle();
      expect(find.text(l.paymentContinueAction), findsNothing);
      expect(find.text(l.paymentCheckAgain), findsOneWidget);
    });

    testWidgets('owner reads answered in reverse order keep the latest state', (
      tester,
    ) async {
      final ready = _order(
        checkoutState: 'resumable',
        resumeProvider: 'stripe',
        providers: [rail('stripe', guest: true)],
      );
      final oldRead = Completer<FakeResponse>();
      final latestRead = Completer<FakeResponse>();
      final tap = Completer<FakeResponse>();
      var reads = 0;
      final backend = providersBackend()
        ..handle(
          'GET',
          _orderPath,
          (_) => switch (++reads) {
            1 => FakeResponse(200, ready),
            2 => oldRead.future,
            3 => latestRead.future,
            _ => const FakeResponse(503, {'code': 'payment_unavailable'}),
          },
        )
        ..handle('POST', '$_orderPath/checkout', (_) => tap.future);
      final container = containerFor(backend);
      await pumpApp(
        tester,
        Scaffold(
          body: SingleChildScrollView(
            child: CheckoutSection(orderReference: _ref, onSettled: () {}),
          ),
        ),
        container: container,
      );
      await tester.pumpAndSettle();
      final l = lookupL(const Locale('en'));
      await tester.tap(find.text(l.paymentContinueAction));
      await tester.pump(const Duration(milliseconds: 50));
      container.invalidate(paymentOrderProvider(_ref));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      expect(reads, 2);
      tap.complete(const FakeResponse(409, {'code': 'payment_under_review'}));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      expect(reads, 3);

      latestRead.complete(
        FakeResponse(200, _order(checkoutState: 'under_review')),
      );
      await tester.pumpAndSettle();
      expect(find.text(l.paymentUnderReviewTitle), findsOneWidget);
      oldRead.complete(FakeResponse(200, ready));
      await tester.pumpAndSettle();
      expect(find.text(l.paymentUnderReviewTitle), findsOneWidget);
      expect(find.text(l.paymentContinueAction), findsNothing);
      expect(find.text(l.paymentFailedBody), findsNothing);

      await tester.tap(find.text(l.paymentCheckAgain));
      await tester.pumpAndSettle();
      expect(find.text(l.paymentUnderReviewTitle), findsOneWidget);
      expect(find.text(l.paymentStatusRefreshFailed), findsOneWidget);
      expect(find.text(l.paymentContinueAction), findsNothing);
    });
  });

  // -------------------------------------------------------------------------
  // Localisation and layout
  // -------------------------------------------------------------------------

  group('EN / FR / AR', () {
    for (final locale in const [Locale('en'), Locale('fr'), Locale('ar')]) {
      testWidgets(
        '${locale.languageCode}: translated, and the link stays LTR',
        (tester) async {
          final server = _Server(link: _link('active'));
          final l = await _pumpSheet(tester, server, locale: locale);

          expect(find.text(l.guestPaymentTitle), findsOneWidget);
          expect(find.text(l.guestShareAction), findsOneWidget);
          expect(find.text(l.guestTrustHint), findsOneWidget);
          final sheetDirection = Directionality.of(
            tester.element(find.text(l.guestShareAction)),
          );
          expect(
            sheetDirection,
            locale.languageCode == 'ar' ? TextDirection.rtl : TextDirection.ltr,
          );
          final urlDirection = Directionality.of(
            tester.element(
              find.text('test.shiptrip.app/pay/guest/tok_j7c_abcdefghijklmnop'),
            ),
          );
          expect(urlDirection, TextDirection.ltr);
        },
      );
    }

    test('no guest copy is left untranslated or identical to English', () {
      // Spot-check the strings a Sender reads first.
      final en = lookupL(const Locale('en'));
      for (final code in const ['fr', 'ar']) {
        final other = lookupL(Locale(code));
        for (final pair in [
          (en.guestPaymentTitle, other.guestPaymentTitle),
          (en.guestPaymentSubtitle, other.guestPaymentSubtitle),
          (en.guestHeroLabel, other.guestHeroLabel),
          (en.guestTrustHint, other.guestTrustHint),
          (en.guestNewLinkRow, other.guestNewLinkRow),
          (en.guestShareAction, other.guestShareAction),
          (en.guestCopyAction, other.guestCopyAction),
          (en.guestStatusExpired, other.guestStatusExpired),
          (en.guestStatusRevoked, other.guestStatusRevoked),
          (en.guestPaidTitle, other.guestPaidTitle),
          (en.guestPayPayerEmail, other.guestPayPayerEmail),
        ]) {
          expect(pair.$2, isNot(pair.$1), reason: '$code: ${pair.$1}');
          expect(pair.$2, isNotEmpty);
        }
      }
    });
  });

  group('layout', () {
    const devices = [
      DeviceProfile.smallAndroid,
      DeviceProfile.iphone,
      DeviceProfile.android,
      DeviceProfile.landscape,
      DeviceProfile.largeText,
    ];
    final states = <String, Map<String, dynamic>>{
      'active': _link('active'),
      'paying': _link('active', inProgress: true),
      'expired': _link('expired'),
    };

    for (final device in devices) {
      for (final locale in const [Locale('en'), Locale('fr'), Locale('ar')]) {
        for (final entry in states.entries) {
          testWidgets(
            '${device.name} ${locale.languageCode} ${entry.key}: no overflow',
            (tester) async {
              final server = _Server(link: entry.value);
              await _pumpSheet(tester, server, locale: locale, device: device);
              expect(tester.takeException(), isNull);
            },
          );
        }
      }
      testWidgets('${device.name}: the paid view fits', (tester) async {
        final server = _Server(
          link: _link('paid', canCreate: false),
          order: _order(status: 'paid', outstanding: 0, paid: 4250),
        );
        await _pumpSheet(
          tester,
          server,
          order: _order(),
          device: device,
          locale: const Locale('ar'),
        );
        expect(tester.takeException(), isNull);
      });
    }

    testWidgets('share, copy and rows clear a 48dp target', (tester) async {
      final server = _Server(link: _link('active'));
      final l = await _pumpSheet(
        tester,
        server,
        device: DeviceProfile.smallAndroid,
      );
      for (final finder in [
        find.widgetWithText(FilledButton, l.guestShareAction),
        find.byTooltip(l.guestCopyAction),
        find.widgetWithText(InkWell, l.guestRevokeAction),
        find.widgetWithText(InkWell, l.guestNewLinkRow),
      ]) {
        final size = tester.getSize(finder);
        expect(size.height, greaterThanOrEqualTo(48), reason: '$finder');
        expect(size.width, greaterThanOrEqualTo(48), reason: '$finder');
      }
    });

    testWidgets('the amount and the link status are announced', (tester) async {
      final handle = tester.ensureSemantics();
      final server = _Server(link: _link('active'));
      final l = await _pumpSheet(tester, server);
      expect(
        find.bySemanticsLabel(
          RegExp('${RegExp.escape(l.guestHeroLabel)} €42\\.50'),
        ),
        findsOneWidget,
      );
      expect(
        find.bySemanticsLabel('${l.guestLinkLabel}, ${l.guestTrustHint}'),
        findsOneWidget,
      );
      handle.dispose();
    });
  });
}
