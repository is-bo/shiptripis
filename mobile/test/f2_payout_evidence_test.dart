import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shiptrip/design/components/forms.dart';
import 'package:shiptrip/domain/payout.dart';
import 'package:shiptrip/features/deals/payment_screen.dart';
import 'package:shiptrip/features/guest/guest_pay_screen.dart';
import 'package:shiptrip/features/profile/dzd_setup_screen.dart';
import 'package:shiptrip/features/profile/payout_detail_screen.dart';
import 'package:shiptrip/features/profile/payout_methods_screen.dart';
import 'package:shiptrip/features/profile/payouts_screen.dart';
import 'package:shiptrip/l10n/app_localizations.dart';

import 'phase8fh6b_payout_screens_test.dart'
    show payoutHistoryFixture, payoutMethodsFixture, payoutMobileFixture;
import 'support/fake_api.dart';
import 'support/harness.dart';
import 'support/payout_choice.dart';

const _capture = bool.fromEnvironment('F2_SCREENSHOTS');
const _phone = DeviceProfile(
  name: '360 px',
  size: Size(360, 800),
  viewPadding: EdgeInsets.only(top: 24, bottom: 24),
);
const _methodsPath = '/api/payouts/methods';

Future<void> _save(WidgetTester tester, GlobalKey key, String path) async {
  expect(tester.takeException(), isNull);
  if (!_capture) return;
  final result = await tester.runAsync(() async {
    final boundary =
        key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    final image = await boundary.toImage();
    expect(image.width, 360);
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    final file = File(path);
    await file.parent.create(recursive: true);
    await file.writeAsBytes(bytes!.buffer.asUint8List());
    image.dispose();
    return true;
  });
  expect(result, true);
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

  for (final language in ['en', 'fr', 'ar']) {
    for (final brightness in Brightness.values) {
      testWidgets('F2 360 px $language ${brightness.name}', (tester) async {
        final locale = Locale(language);
        final l = lookupL(locale);
        final key = GlobalKey();
        Future<void> mount(
          Widget widget,
          FakeBackend backend, {
          double? keyboardInset,
        }) async {
          await pumpApp(
            tester,
            widget,
            container: containerFor(backend),
            device: _phone,
            locale: locale,
            brightness: brightness,
            routed: true,
            keyboardInset: keyboardInset,
            captureBoundary: key,
          );
          await tester.pumpAndSettle();
          expect(
            Directionality.of(tester.element(find.byWidget(widget))),
            language == 'ar' ? TextDirection.rtl : TextDirection.ltr,
          );
        }

        final folder = language != 'fr' && brightness == Brightness.light
            ? '../docs/screenshots/f2'
            : '.dart_tool/f2-evidence';
        Future<void> shot(String state) => _save(
          tester,
          key,
          '$folder/$state-$language-${brightness.name}.png',
        );

        FakeBackend methods(Map<String, dynamic> data) =>
            FakeBackend()..on('GET', _methodsPath, FakeResponse(200, data));

        final rows = payoutHistoryFixture()['results'] as List;
        final history = FakeBackend()
          ..handle(
            'GET',
            '/api/payouts',
            (request) => request.query['page'] == 1
                ? FakeResponse(200, {
                    'count': 31,
                    'next': 'https://example.test/api/payouts?page=2',
                    'results': rows,
                  })
                : const FakeResponse(503),
          );
        await mount(const PayoutsScreen(), history);
        await shot('history');
        await tester.tap(find.text(l.payoutHistoryLoadMore));
        await tester.pumpAndSettle();
        expect(find.text(l.actionRetry), findsOneWidget);
        await shot('history-page-retry');

        await mount(
          const PayoutsScreen(),
          FakeBackend()..on(
            'GET',
            '/api/payouts',
            const FakeResponse(200, {
              'count': 0,
              'next': null,
              'previous': null,
              'results': [],
            }),
          ),
        );
        expect(find.text(l.payoutEmptyTitle), findsOneWidget);
        await shot('history-empty');

        for (final (rail, action) in [
          (PayoutRail.manualDzd, 'configure_dzd'),
          (PayoutRail.stripeEur, 'resume_eur_setup'),
        ]) {
          await mount(
            const PayoutDetailScreen(reference: 'fixture-payout'),
            FakeBackend()..on(
              'GET',
              '/api/payouts/fixture-payout',
              FakeResponse(
                200,
                payoutMobileFixture(
                  reference: 'fixture-payout',
                  rail: rail.wire,
                  dzdAmount: rail == PayoutRail.manualDzd ? 11700 : null,
                  displayState: 'needs_attention',
                  blockingReason: 'payout_setup_required',
                  availableActions: [action],
                ),
              ),
            ),
          );
          expect(
            find.text(
              rail == PayoutRail.manualDzd
                  ? l.payoutActionSetupDzd
                  : l.payoutActionResumeEur,
            ),
            findsOneWidget,
          );
          await shot('detail-${rail.wire}');
        }

        await mount(
          const PayoutMethodsScreen(),
          methods(payoutMethodsFixture()),
        );
        await shot('methods');

        for (final (reason, name) in [
          ('payout_profiles_disabled', 'methods-off'),
          ('payout_traveler_required', 'methods-role'),
          ('email_verification_required', 'methods-email'),
        ]) {
          await mount(
            const PayoutMethodsScreen(),
            methods(
              payoutMethodsFixture(
                setupReason: reason,
                options: [],
                eurActions: [],
                dzdActions: [],
              ),
            ),
          );
          await shot(name);
        }

        await mount(
          const PayoutMethodsScreen(focus: PayoutRail.stripeEur),
          methods(
            payoutMethodsFixture(
              preference: null,
              eurReason: 'stripe_connect_no_countries',
              eurState: 'not_configured',
              eurActions: [],
              country: null,
              countries: [],
              options: ['dzd_only'],
              hasProfile: false,
              dzdState: 'not_configured',
              dzdActions: ['configure_dzd'],
            ),
          ),
        );
        await shot('methods-no-countries');

        await mount(
          const PayoutMethodsScreen(focus: PayoutRail.stripeEur),
          methods(
            payoutMethodsFixture(
              preference: 'eur_only',
              eurReason: 'stripe_connect_unavailable',
              eurActions: [],
              dzdReason: 'payout_dzd_unavailable',
              dzdSupported: false,
              dzdActions: [],
              dzdState: 'not_configured',
              options: ['eur_only'],
              hasProfile: false,
            ),
          ),
        );
        expect(find.text(l.payoutDzdVia), findsNothing);
        await shot('methods-rails-off');

        await mount(
          const PayoutMethodsScreen(focus: PayoutRail.manualDzd),
          methods(
            payoutMethodsFixture(dzdSupported: false, options: ['eur_only']),
          ),
        );
        expect(find.text(l.payoutActionReplaceDzd), findsOneWidget);
        await shot('methods-saved-dzd-off');
        await showPayoutChoices(tester);
        expect(payoutChoice(l.payoutPreferenceBoth), findsOneWidget);

        await mount(
          const PayoutMethodsScreen(focus: PayoutRail.stripeEur),
          methods(
            payoutMethodsFixture(
              preference: null,
              eurState: 'not_configured',
              eurActions: ['configure_eur'],
              countries: ['FR', 'DE', 'ES'],
              country: null,
              hasProfile: false,
              dzdState: 'not_configured',
              dzdActions: ['configure_dzd'],
            ),
          ),
        );
        await tester.tap(find.text(l.payoutActionSetupEur));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));
        expect(find.text(l.payoutLegalCountryTitle), findsOneWidget);
        await shot('legal-country');
        await tester.tap(find.text(l.actionCancel));
        await tester.pumpAndSettle();

        await mount(
          const PayoutMethodsScreen(focus: PayoutRail.stripeEur),
          methods(
            payoutMethodsFixture(
              preference: 'eur_only',
              eurState: 'pending_verification',
              eurActions: ['refresh'],
              hasProfile: false,
              dzdState: 'not_configured',
              dzdActions: ['configure_dzd'],
            ),
          ),
        );
        expect(find.text(l.payoutEurPendingVerificationBody), findsOneWidget);
        await shot('eur-pending');

        await mount(
          const PayoutMethodsScreen(focus: PayoutRail.manualDzd),
          methods(
            payoutMethodsFixture(
              preference: 'eur_only',
              dzdState: 'inactive',
              reviewState: 'pending_review',
            ),
          ),
        );
        expect(find.text(l.payoutDzdConsentAction), findsOneWidget);
        await shot('dzd-review-and-consent');

        await mount(
          const PayoutMethodsScreen(focus: PayoutRail.manualDzd),
          methods(payoutMethodsFixture()),
        );
        expect(find.text('•••• 1234'), findsOneWidget);
        await shot('dzd-approved');

        await mount(
          const DzdSetupScreen(),
          methods(payoutMethodsFixture()),
          keyboardInset: 280,
        );
        final field = find.byType(TextFormField).at(2);
        final labeledField = find.ancestor(
          of: field,
          matching: find.byType(AppTextField),
        );
        await Scrollable.ensureVisible(
          tester.element(labeledField),
          alignment: 0.25,
        );
        await tester.pumpAndSettle();
        await tester.enterText(field, '12345678');
        await tester.pumpAndSettle();
        expect(tester.getRect(field).bottom, lessThanOrEqualTo(520));
        await shot('dzd-form-keyboard');

        await mount(const DzdSetupScreen(), methods(payoutMethodsFixture()));
        await tester.ensureVisible(find.text(l.dzdSubmitAction));
        await tester.pumpAndSettle();
        expect(find.text(l.dzdChequeProofLabel), findsOneWidget);
        await shot('dzd-form-cheque');

        final order = {
          'public_reference': 'fixture-order',
          'purpose': 'deal_balance',
          'status': 'pending',
          'amount_eur_cents': 4200,
          'outstanding_eur_cents': 4200,
          'deal_id': 7,
          'checkout_state': 'ready',
          'providers': [],
          'payment_options_reason': 'payout_preference_required',
        };
        await mount(
          const DealPaymentScreen(dealId: 7),
          FakeBackend()
            ..on('GET', '/api/deals/7', FakeResponse(200, dealFixture(id: 7)))
            ..on(
              'GET',
              '/api/deals/7/payment',
              FakeResponse(200, {
                'deal_id': 7,
                'traveler_reward_eur_cents': 3500,
                'traveler_total_eur_cents': 3500,
                'platform_fee_eur_cents': 700,
                'sender_total_with_boost_eur_cents': 4200,
                'order': order,
              }),
            )
            ..on(
              'GET',
              '/api/payments/orders/fixture-order',
              FakeResponse(200, order),
            )
            ..on(
              'GET',
              '/api/payments/orders/fixture-order/guest-link',
              const FakeResponse(200, {'state': 'none', 'can_create': false}),
            ),
        );
        await tester.ensureVisible(
          find.text(l.paymentPayoutPreferenceRequired),
        );
        await tester.pumpAndSettle();
        await shot('owner-no-rails');

        await mount(
          const GuestPayScreen(token: 'fixture'),
          FakeBackend()..on(
            'GET',
            '/pay/guest/fixture',
            const FakeResponse(200, {
              'checkout_state': 'ready',
              'providers': [],
              'payment_options_reason': 'payment_unavailable',
            }),
          ),
        );
        expect(find.text(l.guestPaymentUnavailable), findsOneWidget);
        await shot('guest-no-rails');
      });
    }
  }
}
