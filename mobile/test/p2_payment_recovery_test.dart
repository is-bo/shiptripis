/// P2 — a payer can never be trapped on a checkout they cannot open.
///
/// A provider once answered with an `http://` link, the app refused it, and
/// the open-checkout card kept handing back the same dead page. These tests
/// hold the two halves of the repair: opening falls back from the external
/// browser to an in-app browser tab and remembers a failure it can retry or
/// copy, and an unpaid request looks unpaid — no Boost, no approached
/// travellers, a status that says the payment is needed.
library;

import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shiptrip/core/money/money.dart';
import 'package:shiptrip/design/components/primitives.dart';
import 'package:shiptrip/features/requests/posting_payment_screen.dart';
import 'package:shiptrip/features/requests/request_detail_screen.dart';
import 'package:shiptrip/l10n/app_localizations.dart';

import 'support/fake_api.dart';
import 'support/harness.dart';
import 'support/request_detail.dart';

const _reference = 'p2-fixture';
const _checkoutPath = '/api/payments/orders/$_reference/checkout';
const _orderPath = '/api/payments/orders/$_reference';
const _phone = DeviceProfile(name: '360 px', size: Size(360, 800));
const _capture = bool.fromEnvironment('P2_SCREENSHOTS');

Map<String, dynamic> _order({required String state}) => {
  'public_reference': _reference,
  'purpose': 'posting_deposit',
  'status': 'pending',
  'amount_eur_cents': 4200,
  'paid_eur_cents': 0,
  'outstanding_eur_cents': 4200,
  'delivery_request_id': 77,
  'checkout_state': state,
  'resume_provider': state == 'resumable' ? 'stripe' : null,
  'providers': [
    {
      'provider': 'stripe',
      'available': true,
      'payment_currency': 'EUR',
      'settlement_amount_minor': 4200,
      'settlement_amount_exponent': 2,
      'supports_guest_payment': true,
    },
    if (state == 'resumable')
      {
        'provider': 'chargily',
        'available': true,
        'payment_currency': 'DZD',
        'settlement_amount_minor': 6300,
        'settlement_amount_exponent': 0,
        'canonical_amount_eur_cents': 4200,
        'eur_dzd_rate': '150.000000',
        'supports_guest_payment': false,
      },
  ],
};

Map<String, dynamic> _price() => {
  'currency': 'EUR',
  'traveler_reward_eur_cents': 3360,
  'economics': {
    'traveler_reward_minor': 3360,
    'commission_rate_bps': 2500,
    'platform_fee_minor': 840,
    'sender_total_minor': 4200,
  },
  'commission_rate_bps': 2500,
  'pricing_version': 'v1',
  'actual_weight_kg': '2.00',
  'volumetric_weight_kg': '1.00',
  'chargeable_weight_kg': '2.0',
};

Map<String, dynamic> _attempt(String checkoutUrl) => {
  'id': 5,
  'provider': 'stripe',
  'status': 'checkout_pending',
  'amount_eur_cents': 4200,
  'payment_currency': 'EUR',
  'is_guest_payment': false,
  'failure_code': '',
  'checkout_url': checkoutUrl,
  'expires_at': '2099-01-01T00:00:00Z',
};

FakeBackend _backend({String state = 'resumable', String? checkoutUrl}) {
  final order = _order(state: state);
  return FakeBackend()
    ..on('GET', '/api/me', FakeResponse(200, meFixture()))
    ..on('GET', '/api/parcels/77', FakeResponse(200, ownRequestFixture(77)))
    ..on('GET', _orderPath, FakeResponse(200, order))
    ..on(
      'GET',
      '/api/parcels/77/posting-deposit',
      FakeResponse(200, {
        'request_status': 'awaiting_deposit',
        'order': order,
        'price': _price(),
      }),
    )
    ..on(
      'POST',
      _checkoutPath,
      FakeResponse(201, _attempt(checkoutUrl ?? 'https://pay.test/c/1')),
    );
}

/// url_launcher's channel, recording every launch with its mode flags and
/// answering [opens] — true by default.
void _stubBrowser(
  WidgetTester tester,
  List<Map<String, dynamic>> launched, {
  bool Function(Map<String, dynamic> call)? opens,
}) {
  tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
    const MethodChannel('plugins.flutter.io/url_launcher'),
    (call) async {
      if (call.method == 'launch') {
        final args = Map<String, dynamic>.from(call.arguments as Map);
        launched.add(args);
        return opens?.call(args) ?? true;
      }
      return true;
    },
  );
  addTearDown(
    () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/url_launcher'),
      null,
    ),
  );
}

void _stubClipboard(WidgetTester tester, List<String> copied) {
  tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
    SystemChannels.platform,
    (call) async {
      if (call.method == 'Clipboard.setData') {
        copied.add((call.arguments as Map)['text'] as String);
      }
      return null;
    },
  );
  addTearDown(
    () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      null,
    ),
  );
}

/// Advances real async work — the checkout call, the launch attempts, the
/// checking view's animation — without running the backup poll to exhaustion.
Future<void> _flush(WidgetTester tester) async {
  for (var i = 0; i < 8; i++) {
    await tester.pump(const Duration(milliseconds: 50));
  }
}

Future<void> _openPayment(WidgetTester tester, FakeBackend backend) async {
  await pumpApp(
    tester,
    const PostingPaymentScreen(requestId: 77),
    container: containerFor(backend),
    device: _phone,
  );
  await tester.pumpAndSettle();
}

Future<void> _tap(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
  await tester.tap(finder);
}

Future<void> _screenshot(
  WidgetTester tester,
  GlobalKey boundary,
  String name,
) async {
  await tester.runAsync(() async {
    final box =
        boundary.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    final image = await box.toImage(pixelRatio: 2);
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    final file = File('build/screenshots/p2/$name.png');
    await file.parent.create(recursive: true);
    await file.writeAsBytes(bytes!.buffer.asUint8List());
    image.dispose();
  });
}

// ---------------------------------------------------------------------------
// Request detail fixtures
// ---------------------------------------------------------------------------

Map<String, dynamic> _request({String status = 'awaiting_deposit'}) => {
  'id': 42,
  'sender_id': 42,
  'status': status,
  'schema_version': 3,
  'title': 'Wedding photos album',
  'description': '',
  'category': 'other',
  'fragile': false,
  'handling_notes': '',
  'declared_value_eur_cents': 0,
  'traveler_reward_eur_cents': 3000,
  'total_offered_reward_eur_cents': 3000,
  'ready_window_start': '2026-10-01T09:00:00Z',
  'ready_window_end': '2026-10-01T11:00:00Z',
  'deadline_at': '2026-10-03T09:00:00Z',
  'media': <Object>[],
};

/// Pricing says the Boost *can* be edited: on an unpaid request the Boost
/// card must still not appear.
Map<String, dynamic> _pricing({String status = 'open', bool canPay = false}) =>
    {
      'delivery_request_id': 42,
      'request_status': status,
      'currency': 'EUR',
      'price': _price(),
      'boost': {'currency': 'EUR', 'boost_eur_cents': 0},
      'chosen_terms': {'terms_status': 'unavailable', 'currency': 'EUR'},
      'payment': {
        'reference': _reference,
        'amount_eur_cents': 4200,
        'paid_eur_cents': canPay ? 0 : 4200,
        'outstanding_eur_cents': canPay ? 4200 : 0,
        'order_status': canPay ? 'pending' : 'paid',
      },
      'deadline_passed': false,
      'auto_refund_at': null,
      'actions': {
        'can_pay': canPay,
        'can_edit_boost': true,
        'can_extend_deadline': false,
        'can_cancel': true,
      },
    };

FakeBackend _detailBackend({required String status, String? checkoutState}) {
  return FakeBackend()
    ..on('GET', '/api/me', FakeResponse(200, meFixture()))
    ..on('GET', '/api/parcels/42', FakeResponse(200, _request(status: status)))
    ..on(
      'GET',
      '/api/parcels/42/posting-deposit',
      FakeResponse(200, {
        'request_status': status,
        'order': checkoutState == null ? null : _order(state: checkoutState),
        'price': _price(),
      }),
    )
    ..on(
      'GET',
      '/api/parcels/42/pricing',
      FakeResponse(
        200,
        _pricing(status: status, canPay: status == 'awaiting_deposit'),
      ),
    )
    ..on('GET', '/api/matches', FakeResponse(200, <Object>[]));
}

Future<void> _openDetail(WidgetTester tester, FakeBackend backend) async {
  await pumpApp(
    tester,
    const RequestDetailScreen(requestId: 42),
    container: containerFor(backend),
    device: _phone,
  );
  await tester.pumpAndSettle();
}

void main() {
  if (_capture) {
    setUpAll(() async {
      for (final (family, file) in [
        ('Fraunces', 'assets/fonts/Fraunces-Variable.ttf'),
        ('DMSans', 'assets/fonts/DMSans-Variable.ttf'),
        ('NotoSansArabic', 'assets/fonts/NotoSansArabic-Variable.ttf'),
        ('MaterialIcons', 'fonts/MaterialIcons-Regular.otf'),
      ]) {
        await (FontLoader(family)..addFont(rootBundle.load(file))).load();
      }
    });
  }

  group('opening the payment page', () {
    testWidgets('both browser modes failing shows the failure card and copies '
        'the link', (tester) async {
      final launched = <Map<String, dynamic>>[];
      final copied = <String>[];
      _stubBrowser(tester, launched, opens: (_) => false);
      _stubClipboard(tester, copied);
      final backend = _backend(checkoutUrl: 'https://pay.test/c/1');
      await _openPayment(tester, backend);
      final l = lookupL(const Locale('en'));

      await _tap(tester, find.text(l.paymentContinueAction));
      await _flush(tester);
      await tester.pumpAndSettle();

      expect(find.text(l.paymentOpenFailedTitle), findsOneWidget);
      expect(find.text(l.paymentWaitingTitle), findsNothing);
      expect(find.text(l.paymentCopyLink), findsOneWidget);
      // External first, then a browser tab inside Wassla.
      expect(launched.map((call) => call['useWebView']), [false, true]);

      await _tap(tester, find.text(l.paymentCopyLink));
      await tester.pump();
      expect(copied, ['https://pay.test/c/1']);
      await tester.pumpWidget(const SizedBox.shrink());
    });

    testWidgets('the in-app browser tab is the fallback when the external '
        'browser refuses', (tester) async {
      final launched = <Map<String, dynamic>>[];
      _stubBrowser(
        tester,
        launched,
        opens: (call) => call['useWebView'] == true,
      );
      await _openPayment(tester, _backend());
      final l = lookupL(const Locale('en'));

      await _tap(tester, find.text(l.paymentContinueAction));
      await _flush(tester);
      await _flush(tester);

      expect(find.text(l.payResultCheckingTitle), findsOneWidget);
      expect(find.text(l.paymentOpenFailedTitle), findsNothing);
      expect(launched, hasLength(2));
      await tester.pumpWidget(const SizedBox.shrink());
    });

    testWidgets(
      'Start over asks the server once to replace the open checkout',
      (tester) async {
        final launched = <Map<String, dynamic>>[];
        _stubBrowser(tester, launched);
        final backend = _backend(checkoutUrl: 'https://pay.test/c/2');
        await _openPayment(tester, backend);
        final l = lookupL(const Locale('en'));

        await _tap(tester, find.text(l.paymentStartOver));
        await _flush(tester);
        await _flush(tester);

        final sent = backend.to('POST', _checkoutPath);
        expect(sent, hasLength(1));
        expect(sent.single.body, {
          'provider': 'stripe',
          'time_zone': 'Europe/Paris',
          'pay_in_euros': true,
          'restart': true,
        });
        expect(launched.map((call) => call['url']), ['https://pay.test/c/2']);
        expect(find.text(l.payResultCheckingTitle), findsOneWidget);
        await tester.pumpWidget(const SizedBox.shrink());
      },
    );

    testWidgets('a Start over refused as in progress says so and keeps the '
        'waiting card', (tester) async {
      final launched = <Map<String, dynamic>>[];
      _stubBrowser(tester, launched);
      final backend = _backend()
        ..on(
          'POST',
          _checkoutPath,
          const FakeResponse(409, {
            'code': 'checkout_in_progress',
            'detail': 'A payment for this order is already under way.',
          }),
        );
      await _openPayment(tester, backend);
      final l = lookupL(const Locale('en'));

      await _tap(tester, find.text(l.paymentStartOver));
      await _flush(tester);
      await tester.pumpAndSettle();

      expect(find.text(l.paymentInProgressTitle), findsOneWidget);
      expect(find.text(l.paymentWaitingTitle), findsOneWidget);
      expect(launched, isEmpty);
      await tester.pumpWidget(const SizedBox.shrink());
    });

    testWidgets('a non-https link is refused without launching or offering a '
        'copy', (tester) async {
      final launched = <Map<String, dynamic>>[];
      _stubBrowser(tester, launched);
      await _openPayment(
        tester,
        _backend(checkoutUrl: 'http://pay.test/insecure'),
      );
      final l = lookupL(const Locale('en'));

      await _tap(tester, find.text(l.paymentContinueAction));
      await _flush(tester);
      await tester.pumpAndSettle();

      expect(find.text(l.paymentOpenFailedTitle), findsOneWidget);
      expect(find.text(l.paymentCopyLink), findsNothing);
      expect(launched, isEmpty);
      await tester.pumpWidget(const SizedBox.shrink());
    });

    testWidgets('two fast taps on Start over open one checkout, not two', (
      tester,
    ) async {
      final launched = <Map<String, dynamic>>[];
      _stubBrowser(tester, launched);
      final backend = _backend();
      await _openPayment(tester, backend);
      final l = lookupL(const Locale('en'));
      await tester.ensureVisible(find.text(l.paymentStartOver));
      await tester.pumpAndSettle();

      await tester.tap(find.text(l.paymentStartOver));
      await tester.tap(find.text(l.paymentStartOver), warnIfMissed: false);
      await _flush(tester);
      await _flush(tester);

      expect(backend.to('POST', _checkoutPath), hasLength(1));
      await tester.pumpWidget(const SizedBox.shrink());
    });
  });

  group('an unpaid request looks unpaid', () {
    testWidgets('the notice says not published, and Boost and matches are '
        'gone', (tester) async {
      final backend = _detailBackend(status: 'awaiting_deposit');
      await _openDetail(tester, backend);
      final l = lookupL(const Locale('en'));

      expect(find.text(l.requestNotPublishedTitle), findsOneWidget);
      expect(find.text(l.requestAwaitingDepositNotice), findsOneWidget);
      expect(find.text(l.requestStatusAwaitingDeposit), findsOneWidget);
      expect(backend.to('GET', '/api/parcels/42/pricing'), isNotEmpty);
      expect(
        find.text(
          l.postingPaymentPayAction(
            Money.eurCents(4200).format(const Locale('en')),
          ),
        ),
        findsOneWidget,
      );

      // A lazy list builds only what it shows: scroll to the end before
      // claiming a section is absent.
      await tester.drag(find.byType(ListView), const Offset(0, -4000));
      await tester.pumpAndSettle();
      expect(find.text(l.requestMatchesSection), findsNothing);
      expect(find.text(l.boostSeenFirst), findsNothing);
      expect(await openCancelEntry(tester), findsOneWidget);
      await tester.pumpWidget(const SizedBox.shrink());
    });

    testWidgets('an open resumable deposit order reads Continue payment', (
      tester,
    ) async {
      final backend = _detailBackend(
        status: 'awaiting_deposit',
        checkoutState: 'resumable',
      );
      await _openDetail(tester, backend);
      final l = lookupL(const Locale('en'));

      expect(find.text(l.paymentContinueAction), findsOneWidget);
      expect(
        find.text(
          l.postingPaymentPayAction(
            Money.eurCents(4200).format(const Locale('en')),
          ),
        ),
        findsNothing,
      );
      await tester.pumpWidget(const SizedBox.shrink());
    });

    testWidgets('an open request still shows the travellers approached', (
      tester,
    ) async {
      final backend = _detailBackend(status: 'open')
        ..on(
          'GET',
          '/api/matches',
          FakeResponse(200, [
            {
              'id': 9,
              'parcel_id': 42,
              'journey_id': 21,
              'sender_id': 42,
              'traveler_id': 99,
              'sender_name': 'Amina',
              'traveler_name': 'Karim',
              'status': 'pending',
            },
          ]),
        );
      await _openDetail(tester, backend);
      final l = lookupL(const Locale('en'));

      await tester.scrollUntilVisible(
        find.text(l.requestMatchesSection),
        300,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();
      expect(find.text(l.requestMatchesSection), findsOneWidget);
      expect(find.text('Karim'), findsOneWidget);
      expect(backend.to('GET', '/api/matches'), isNotEmpty);
      expect(find.text(l.requestNotPublishedTitle), findsNothing);
      await tester.pumpWidget(const SizedBox.shrink());
    });
  });

  group('360 px, English and Arabic', () {
    for (final language in ['en', 'ar']) {
      final locale = Locale(language);
      final rtl = language == 'ar';

      testWidgets('the waiting card in $language', (tester) async {
        final boundary = GlobalKey();
        await pumpApp(
          tester,
          const PostingPaymentScreen(requestId: 77),
          container: containerFor(_backend()),
          device: _phone,
          locale: locale,
          captureBoundary: boundary,
        );
        await tester.pumpAndSettle();
        final l = lookupL(locale);
        final title = find.text(l.paymentWaitingTitle);
        expect(title, findsOneWidget);
        expect(
          Directionality.of(tester.element(title)),
          rtl ? TextDirection.rtl : TextDirection.ltr,
        );
        await tester.ensureVisible(find.text(l.paymentContinueAction));
        await tester.pumpAndSettle();
        expect(find.text(l.paymentStartOver), findsOneWidget);
        expect(tester.takeException(), isNull);
        if (_capture) {
          await _screenshot(tester, boundary, 'waiting-$language');
        }
        await tester.pumpWidget(const SizedBox.shrink());
      });

      testWidgets('the failed card in $language', (tester) async {
        final boundary = GlobalKey();
        final launched = <Map<String, dynamic>>[];
        _stubBrowser(tester, launched, opens: (_) => false);
        await pumpApp(
          tester,
          const PostingPaymentScreen(requestId: 77),
          container: containerFor(_backend()),
          device: _phone,
          locale: locale,
          captureBoundary: boundary,
        );
        await tester.pumpAndSettle();
        final l = lookupL(locale);
        await _tap(tester, find.text(l.paymentContinueAction));
        await _flush(tester);
        await tester.pumpAndSettle();

        final title = find.text(l.paymentOpenFailedTitle);
        expect(title, findsOneWidget);
        expect(
          Directionality.of(tester.element(title)),
          rtl ? TextDirection.rtl : TextDirection.ltr,
        );
        await tester.ensureVisible(find.text(l.paymentCopyLink));
        await tester.pumpAndSettle();
        expect(find.text(l.paymentStartOver), findsOneWidget);
        expect(tester.takeException(), isNull);
        if (_capture) {
          await _screenshot(tester, boundary, 'failed-$language');
        }
        await tester.pumpWidget(const SizedBox.shrink());
      });

      testWidgets('the unpaid request detail in $language', (tester) async {
        final boundary = GlobalKey();
        await pumpApp(
          tester,
          const RequestDetailScreen(requestId: 42),
          container: containerFor(_detailBackend(status: 'awaiting_deposit')),
          device: _phone,
          locale: locale,
          captureBoundary: boundary,
        );
        await tester.pumpAndSettle();
        final l = lookupL(locale);

        final notice = find.text(l.requestNotPublishedTitle);
        expect(notice, findsOneWidget);
        expect(
          Directionality.of(tester.element(notice)),
          rtl ? TextDirection.rtl : TextDirection.ltr,
        );
        expect(tester.takeException(), isNull);
        if (_capture) {
          await _screenshot(tester, boundary, 'unpaid-top-$language');
        }

        expect(
          find.widgetWithText(
            AppButton,
            l.postingPaymentPayAction(Money.eurCents(4200).format(locale)),
          ),
          findsOneWidget,
        );
        expect(await openCancelEntry(tester), findsOneWidget);
        expect(tester.takeException(), isNull);
        if (_capture) {
          await _screenshot(tester, boundary, 'unpaid-$language');
        }
        await tester.pumpWidget(const SizedBox.shrink());
      });
    }
  });
}
