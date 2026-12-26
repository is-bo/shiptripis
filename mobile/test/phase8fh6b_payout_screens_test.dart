/// Phase 8F-H6B: Traveler Mobile Payout UX tests.
///
/// Asserts on:
/// - PayoutMethodsScreen: preference selection, EUR/DZD cards, dynamic actions.
/// - DzdSetupScreen: strictly 6 inputs, NO NIP anywhere, mandated cheque copy in EN/FR/AR.
/// - PayoutDetailScreen: canonical EUR, frozen DZD + rate, display states, blocking reasons.
/// - PayoutsScreen: paginated history list, tapping detail.
/// - DeliveryScreen: payoutSummary integration.
/// - RTL / Localization verification.
library;

import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:shiptrip/app/router.dart';
import 'package:shiptrip/core/push/push_coordinator.dart';
import 'package:shiptrip/core/session/session.dart';
import 'package:shiptrip/design/components/primitives.dart';
import 'package:shiptrip/domain/account.dart';
import 'package:shiptrip/domain/notification.dart';
import 'package:shiptrip/domain/payout.dart';
import 'package:shiptrip/features/common/delivery_card.dart';
import 'package:shiptrip/features/deals/deal_details_screen.dart';
import 'package:shiptrip/features/profile/dzd_setup_screen.dart';
import 'package:shiptrip/features/profile/payout_detail_screen.dart';
import 'package:shiptrip/features/profile/payout_methods_screen.dart';
import 'package:shiptrip/features/profile/payouts_screen.dart';
import 'package:shiptrip/l10n/app_localizations.dart';
import 'package:url_launcher_platform_interface/link.dart';
import 'package:url_launcher_platform_interface/url_launcher_platform_interface.dart';

import 'support/fake_api.dart';
import 'support/harness.dart';
import 'support/payout_choice.dart';

/// The phone's browser: records how each link was opened.
class _FakeBrowser extends UrlLauncherPlatform {
  _FakeBrowser({required this.hasTabs});

  final bool hasTabs;
  final opened = <(String, PreferredLaunchMode)>[];

  @override
  LinkDelegate? get linkDelegate => null;

  @override
  Future<bool> supportsMode(PreferredLaunchMode mode) async =>
      mode != PreferredLaunchMode.inAppBrowserView || hasTabs;

  @override
  Future<bool> launchUrl(String url, LaunchOptions options) async {
    opened.add((url, options.mode));
    return true;
  }
}

class _FixedSession extends SessionController {
  _FixedSession(this._account);
  final Account _account;

  @override
  SessionState build() => SessionSignedIn(_account, sid: 'sid-a');
}

ProviderContainer _payoutDetailContainer(FakeBackend backend) {
  final store = FakeTokenStore();
  return ProviderContainer(
    overrides: [
      tokenStoreProvider.overrideWithValue(store),
      sessionCoreProvider.overrideWithValue(backend.session),
      fakeApiClient(backend),
      sessionProvider.overrideWith(
        () => _FixedSession(Account.fromJson(meFixture())),
      ),
    ],
  );
}

Map<String, dynamic> payoutMethodsFixture({
  String? preference = 'both',
  String eurState = 'ready',
  String dzdState = 'ready',
  List<String> eurActions = const ['manage_eur', 'refresh'],
  List<String> dzdActions = const ['replace_dzd_profile'],
  String? setupReason,
  String? eurReason,
  String? dzdReason,
  bool dzdSupported = true,
  List<String> countries = const ['FR', 'DE', 'ES'],
  String? country = 'FR',
  List<String> options = const ['eur_only', 'dzd_only', 'both'],
  bool hasProfile = true,
  String reviewState = 'approved',
  int dzdRevision = 1,
  Map<String, dynamic>? requirements,
}) => {
  'contract_version': 'f1.v1',
  'preference': preference,
  'preference_required':
      preference == null && setupReason != 'payout_profiles_disabled',
  'revisions': {'EUR': 2, 'DZD': dzdRevision},
  'setup': {
    'available': setupReason == null,
    'unavailable_reason': setupReason,
    'preference_options': options,
  },
  'available_actions': [...eurActions, ...dzdActions],
  'eur': {
    'state': eurState,
    'ready': eurState == 'ready',
    'supported': true,
    'country': country,
    'country_supported': country == null ? null : countries.contains(country),
    'selectable': options.contains('eur_only'),
    'unavailable_reason': eurReason,
    'available_actions': eurActions,
    'supported_countries': countries,
    'requirements': ?requirements,
  },
  'dzd': {
    'state': dzdState,
    'ready': dzdState == 'ready',
    'supported': dzdSupported,
    'selectable': options.contains('dzd_only') || options.contains('both'),
    'country': 'DZ',
    'unavailable_reason': dzdReason,
    'profile': !hasProfile
        ? null
        : {
            'reference': 'profile-fixture',
            'review_state': reviewState,
            'ccp_last_four': '1234',
            'rip_last_four': '5678',
            'submitted_at': '2026-09-01T12:00:00Z',
          },
    'available_actions': dzdActions,
  },
};

const _methodsPath = '/api/payouts/methods';
const _proofPath = '/api/payouts/proofs';
const _profilePath = '/api/payouts/profiles/dzd';

Future<void> _tapAndWaitForFile(
  WidgetTester tester,
  Finder target,
  bool Function() complete,
) async {
  await tester.ensureVisible(target);
  await tester.pumpAndSettle();
  await tester.tap(target);
  for (var frame = 0; frame < 100; frame++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 10)),
    );
    await tester.pump(const Duration(milliseconds: 16));
    if (complete()) {
      await tester.pumpAndSettle();
      return;
    }
  }
  fail('The payout upload did not reach the expected state.');
}

void _mockChannel(
  WidgetTester tester,
  String name,
  Future<Object?> Function(MethodCall) handle,
) {
  final channel = MethodChannel(name);
  final messenger = tester.binding.defaultBinaryMessenger;
  messenger.setMockMethodCallHandler(channel, handle);
  addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
}

Future<void> _fillDzdCheque(WidgetTester tester) async {
  final path = File('assets/branding/wassla-symbol-navy.png').absolute.path;
  _mockChannel(tester, 'plugins.flutter.io/image_picker', (_) async => path);
  final fields = find.byType(TextFormField);
  for (final (index, value) in [
    (0, 'Fixture'),
    (1, 'Traveler'),
    (2, '١٢٣٤٥٦٧٨'),
    (3, '90'),
    (4, '00799999001234567890'),
  ]) {
    await tester.ensureVisible(fields.at(index));
    await tester.enterText(fields.at(index), value);
  }
  final picker = find.text('Photo of the full crossed cheque');
  await tester.ensureVisible(picker);
  await tester.pumpAndSettle();
  await tester.tap(picker);
  await tester.pumpAndSettle();
  await tester.tap(find.text('From gallery'));
  await tester.pumpAndSettle();
}

Map<String, dynamic> payoutMobileFixture({
  String reference = 'po-ref-123',
  int dealId = 42,
  String rail = 'manual_dzd',
  int amountEurCents = 4500,
  int? dzdAmount = 11700,
  int? fxRateMicros = 260000000,
  String displayState = 'paid',
  String? blockingReason,
  List<String> availableActions = const ['view_deal'],
}) => {
  'reference': reference,
  'deal_id': dealId,
  'rail': rail,
  'amount_eur_cents': amountEurCents,
  'settlement_currency': dzdAmount != null ? 'DZD' : 'EUR',
  'dzd_amount': dzdAmount,
  'fx_rate_micros': fxRateMicros,
  'state': switch (displayState) {
    'needs_attention' => 'blocked',
    'protection_active' => 'scheduled',
    _ => displayState,
  },
  'display_state': displayState,
  'message_key': 'payout.$displayState',
  'protection_active': false,
  'blocking_reason': blockingReason,
  'available_actions': availableActions,
  'created_at': '2026-09-01T10:00:00Z',
  'paid_at': displayState == 'paid' ? '2026-09-03T10:00:00Z' : null,
};

Map<String, dynamic> payoutHistoryFixture() => {
  'count': 2,
  'next': null,
  'previous': null,
  'results': [
    {
      'id': 101,
      'deal_id': 42,
      'amount_eur_cents': 4500,
      'method': 'dzd_manual',
      'status': 'paid',
      'reference': 'po-ref-101',
      'payout_currency': 'DZD',
      'payout_amount': '11700',
      'created_at': '2026-09-01T10:00:00Z',
      'paid_at': '2026-09-03T10:00:00Z',
      'mobile': payoutMobileFixture(
        reference: 'po-ref-101',
        dealId: 42,
        rail: 'manual_dzd',
        amountEurCents: 4500,
        dzdAmount: 11700,
        displayState: 'paid',
      ),
    },
    {
      'id': 102,
      'deal_id': 43,
      'amount_eur_cents': 3000,
      'method': 'stripe',
      'status': 'protection_active',
      'reference': 'po-ref-102',
      'payout_currency': 'EUR',
      'payout_amount': '30.00',
      'created_at': '2026-09-04T10:00:00Z',
      'mobile': payoutMobileFixture(
        reference: 'po-ref-102',
        dealId: 43,
        rail: 'stripe_eur',
        amountEurCents: 3000,
        dzdAmount: null,
        displayState: 'protection_active',
      ),
    },
  ],
};

void main() {
  group('PayoutMethodsScreen', () {
    for (final (reason, text) in [
      ('payout_traveler_required', 'Enable the traveler role'),
      ('email_verification_required', 'Confirm your email address'),
    ]) {
      testWidgets('renders the server gate $reason with no setup writes', (
        tester,
      ) async {
        final backend = FakeBackend()
          ..on(
            'GET',
            _methodsPath,
            FakeResponse(
              200,
              payoutMethodsFixture(
                preference: null,
                setupReason: reason,
                eurActions: [],
                dzdActions: [],
                options: [],
                hasProfile: false,
              ),
            ),
          );
        var openedEmail = false;
        await pumpApp(
          tester,
          const PayoutMethodsScreen(),
          routed: true,
          container: containerFor(backend),
          extraRoutes: [
            GoRoute(
              name: Routes.verifyEmail,
              path: '/verify-fixture',
              builder: (context, state) {
                openedEmail = true;
                return const Scaffold();
              },
            ),
          ],
        );
        await tester.pumpAndSettle();
        expect(find.textContaining(text), findsOneWidget);
        expect(find.byType(RadioListTile<PayoutPreference>), findsNothing);
        expect(
          backend.requests.where((request) => request.method != 'GET'),
          isEmpty,
        );
        if (reason == 'email_verification_required') {
          await tester.tap(find.text('Confirm email'));
          await tester.pumpAndSettle();
          expect(openedEmail, true);
        }
      });
    }

    testWidgets(
      'Connect off shows its reason and DZD intake off hides fresh DZD setup',
      (tester) async {
        final backend = FakeBackend()
          ..on(
            'GET',
            _methodsPath,
            FakeResponse(
              200,
              payoutMethodsFixture(
                preference: 'eur_only',
                eurReason: 'stripe_connect_unavailable',
                eurActions: [],
                dzdState: 'not_configured',
                dzdReason: 'payout_dzd_unavailable',
                dzdSupported: false,
                dzdActions: [],
                options: ['eur_only'],
                hasProfile: false,
              ),
            ),
          );
        await pumpRouted(
          tester,
          const PayoutMethodsScreen(),
          container: containerFor(backend),
        );
        await tester.pumpAndSettle();
        expect(
          find.text('EUR payout setup is currently unavailable.'),
          findsOneWidget,
        );
        expect(find.text('CCP, for an account in Algeria'), findsNothing);
        expect(
          find.text(
            'Add your CCP account and crossed cheque to receive payouts in Algeria.',
          ),
          findsNothing,
        );
        expect(find.text('Set up my bank account'), findsNothing);
        expect(find.text('Add my CCP account'), findsNothing);
        expect(find.text('Accept DZD for future payments'), findsNothing);
        expect(find.text('Bank account'), findsOneWidget);
        expect(find.byType(RadioGroup<PayoutPreference>), findsNothing);
      },
    );

    testWidgets(
      'dinars off leaves one bank account, even with a saved CCP account',
      (tester) async {
        for (final preference in ['eur_only', 'both']) {
          final backend = FakeBackend()
            ..on(
              'GET',
              _methodsPath,
              FakeResponse(
                200,
                payoutMethodsFixture(
                  preference: preference,
                  dzdSupported: false,
                  dzdState: preference == 'both' ? 'ready' : 'inactive',
                  dzdReason: 'payout_dzd_unavailable',
                  options: ['eur_only'],
                ),
              ),
            )
            // A dinar payout already paid is owed to nobody.
            ..on(
              'GET',
              '/api/payouts',
              FakeResponse(200, payoutHistoryFixture()),
            );
          await pumpRouted(
            tester,
            const PayoutMethodsScreen(),
            container: containerFor(backend),
          );
          await tester.pumpAndSettle();
          expect(find.text('Bank account'), findsOneWidget);
          expect(find.text('Stripe, account in France'), findsOneWidget);
          expect(find.text('Ready'), findsOneWidget);
          expect(find.textContaining('Euro'), findsNothing);
          expect(find.text('Dinars'), findsNothing);
          expect(find.textContaining('CCP'), findsNothing);
          expect(find.textContaining('DZD'), findsNothing);
          expect(find.byType(RadioGroup<PayoutPreference>), findsNothing);
          expect(find.text('Use this bank account'), findsNothing);
          expect(find.text('See past payments'), findsOneWidget);
          await tester.pumpWidget(const SizedBox());
        }
      },
    );

    testWidgets('dinars off still shows the CCP account to a traveler owed '
        'dinars', (tester) async {
      final history = payoutHistoryFixture();
      (history['results'] as List).first['mobile'] = payoutMobileFixture(
        displayState: 'needs_attention',
        blockingReason: 'payout_profile_needs_attention',
      );
      final backend = FakeBackend()
        ..on(
          'GET',
          _methodsPath,
          FakeResponse(
            200,
            payoutMethodsFixture(
              dzdSupported: false,
              dzdState: 'needs_attention',
              reviewState: 'needs_attention',
              options: ['eur_only'],
            ),
          ),
        )
        ..on('GET', '/api/payouts', FakeResponse(200, history));
      await pumpRouted(
        tester,
        const PayoutMethodsScreen(),
        container: containerFor(backend),
      );
      await tester.pumpAndSettle();
      expect(find.text('Euros'), findsOneWidget);
      expect(find.text('Dinars'), findsOneWidget);
      expect(find.text('Update payout information'), findsOneWidget);
      expect(find.byType(RadioGroup<PayoutPreference>), findsNothing);
    });

    testWidgets('dinars off lets a dinar-only traveler use the bank account '
        'they already have', (tester) async {
      var saved = false;
      Map<String, dynamic> methods() {
        final data = payoutMethodsFixture(
          preference: saved ? 'eur_only' : 'dzd_only',
          dzdSupported: false,
          dzdReason: 'payout_dzd_unavailable',
          dzdActions: [],
          options: ['eur_only'],
        );
        (data['eur'] as Map)['account_country'] = 'FR';
        return data;
      }

      final backend = FakeBackend()
        ..handle('GET', _methodsPath, (_) => FakeResponse(200, methods()))
        ..handle('PATCH', _methodsPath, (request) {
          expect(request.body['preference'], 'eur_only');
          expect(request.body['country'], 'FR');
          saved = true;
          return FakeResponse(200, methods());
        });
      await pumpRouted(
        tester,
        const PayoutMethodsScreen(),
        container: containerFor(backend),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Use this bank account'));
      await tester.pumpAndSettle();
      expect(backend.to('PATCH', _methodsPath), hasLength(1));
      expect(find.text('Use this bank account'), findsNothing);
      expect(find.text('Bank account'), findsOneWidget);
    });

    testWidgets(
      'an unavailable saved DZD preference lets EUR setup save EUR only',
      (tester) async {
        final opened = <String>[];
        _mockChannel(tester, 'plugins.flutter.io/url_launcher', (call) async {
          opened.add((call.arguments as Map)['url'] as String);
          return true;
        });
        final backend = FakeBackend()
          ..on(
            'GET',
            _methodsPath,
            FakeResponse(
              200,
              payoutMethodsFixture(
                preference: 'dzd_only',
                country: null,
                countries: ['FR'],
                options: ['eur_only'],
                dzdSupported: false,
                dzdReason: 'payout_dzd_unavailable',
                dzdActions: [],
                dzdState: 'not_configured',
                hasProfile: false,
                eurState: 'not_configured',
                eurActions: ['configure_eur'],
              ),
            ),
          )
          ..on(
            'PATCH',
            _methodsPath,
            FakeResponse(
              200,
              payoutMethodsFixture(
                preference: 'eur_only',
                country: 'FR',
                options: ['eur_only'],
                dzdSupported: false,
                hasProfile: false,
                eurState: 'not_configured',
                eurActions: ['configure_eur'],
              ),
            ),
          )
          ..on(
            'POST',
            '$_methodsPath/stripe/onboarding',
            const FakeResponse(201, {
              'onboarding_url': 'https://connect.stripe.com/fixture',
            }),
          );
        await pumpRouted(
          tester,
          const PayoutMethodsScreen(focus: PayoutRail.stripeEur),
          container: containerFor(backend),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text('Set up my bank account'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));
        await tester.tap(find.text('France'));
        await tester.pumpAndSettle();
        final patches = backend.to('PATCH', _methodsPath);
        expect(patches, hasLength(1));
        expect(patches.single.body['preference'], 'eur_only');
        expect(opened, ['https://connect.stripe.com/fixture']);
      },
    );

    testWidgets('a dinar payout opens profile management with DZD intake off', (
      tester,
    ) async {
      final backend = FakeBackend()
        ..on(
          'GET',
          _methodsPath,
          FakeResponse(
            200,
            payoutMethodsFixture(options: ['eur_only'], dzdSupported: false),
          ),
        );
      await pumpRouted(
        tester,
        const PayoutMethodsScreen(focus: PayoutRail.manualDzd),
        container: containerFor(backend),
      );
      await tester.pumpAndSettle();
      expect(find.text('•••• 1234'), findsOneWidget);
      expect(find.text('Update payout information'), findsOneWidget);
      expect(find.byType(RadioGroup<PayoutPreference>), findsNothing);
      expect(backend.to('PATCH', _methodsPath), isEmpty);
    });

    for (final (name, platform, hasTabs, action, mode) in const [
      (
        'setup opens over the app on Android',
        TargetPlatform.android,
        true,
        'resume_eur_setup',
        PreferredLaunchMode.inAppBrowserView,
      ),
      (
        'setup opens in the browser on an Android phone without tabs',
        TargetPlatform.android,
        false,
        'resume_eur_setup',
        PreferredLaunchMode.externalApplication,
      ),
      (
        'setup opens in Safari on iPhone',
        TargetPlatform.iOS,
        true,
        'resume_eur_setup',
        PreferredLaunchMode.externalApplication,
      ),
      (
        'manage payout account opens over the app on Android',
        TargetPlatform.android,
        true,
        'manage_eur',
        PreferredLaunchMode.inAppBrowserView,
      ),
      (
        'manage payout account opens in the browser on Android without tabs',
        TargetPlatform.android,
        false,
        'manage_eur',
        PreferredLaunchMode.externalApplication,
      ),
      (
        'manage payout account opens in Safari on iPhone',
        TargetPlatform.iOS,
        true,
        'manage_eur',
        PreferredLaunchMode.externalApplication,
      ),
    ]) {
      testWidgets(name, (tester) async {
        final browser = _FakeBrowser(hasTabs: hasTabs);
        final previous = UrlLauncherPlatform.instance;
        UrlLauncherPlatform.instance = browser;
        addTearDown(() => UrlLauncherPlatform.instance = previous);
        final backend = FakeBackend()
          ..handle(
            'GET',
            _methodsPath,
            (_) =>
                FakeResponse(200, payoutMethodsFixture(eurActions: [action])),
          )
          ..handle(
            'POST',
            '$_methodsPath/stripe/onboarding',
            (_) => const FakeResponse(201, {
              'onboarding_url': 'https://wassla.eu/fixture',
            }),
          );
        await pumpRouted(
          tester,
          const PayoutMethodsScreen(focus: PayoutRail.stripeEur),
          container: containerFor(backend),
        );
        await tester.pumpAndSettle();
        final l = L.of(tester.element(find.byType(PayoutMethodsScreen)));
        await tester.tap(
          find.text(
            action == 'manage_eur'
                ? l.payoutActionManageEur
                : l.payoutActionResumeEur,
          ),
        );
        await tester.pumpAndSettle();
        expect(
          backend.to('POST', '$_methodsPath/stripe/onboarding'),
          hasLength(1),
        );
        expect(browser.opened, [('https://wassla.eu/fixture', mode)]);
      }, variant: TargetPlatformVariant.only(platform));
    }

    testWidgets(
      'declares an open EUR country, opens Stripe, and reads readiness on return',
      (tester) async {
        final opened = <String>[];
        _mockChannel(tester, 'plugins.flutter.io/url_launcher', (call) async {
          opened.add((call.arguments as Map)['url'] as String);
          return true;
        });
        var returned = false;
        var saved = false;
        Map<String, dynamic> methods() => payoutMethodsFixture(
          preference: saved ? 'eur_only' : null,
          eurState: returned ? 'pending_verification' : 'not_configured',
          eurActions: returned ? ['refresh'] : ['configure_eur'],
          country: saved ? 'FR' : null,
          countries: ['FR'],
          hasProfile: false,
        );
        final backend = FakeBackend()
          ..handle('GET', _methodsPath, (_) => FakeResponse(200, methods()))
          ..handle('PATCH', _methodsPath, (request) {
            expect(request.body, {
              'preference': 'eur_only',
              'eur_revision': 2,
              'dzd_revision': 1,
              'country': 'FR',
              'consent_policy': 'payout_profile_v1',
            });
            saved = true;
            return FakeResponse(200, methods());
          })
          ..handle('POST', '$_methodsPath/stripe/onboarding', (request) {
            expect(saved, true);
            expect(request.body, {'country': 'FR'});
            return const FakeResponse(201, {
              'onboarding_url': 'https://connect.stripe.com/fixture',
            });
          })
          ..handle('POST', '$_methodsPath/stripe/refresh', (_) {
            returned = true;
            return const FakeResponse(200, {
              'method': {
                'mobile': {'state': 'pending_verification', 'ready': false},
              },
            });
          });
        await pumpRouted(
          tester,
          const PayoutMethodsScreen(focus: PayoutRail.stripeEur),
          container: containerFor(backend),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text('Set up my bank account'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));
        expect(find.text('Where is your bank account?'), findsOneWidget);
        expect(find.text('France'), findsOneWidget);
        expect(find.text('Germany'), findsNothing);
        await tester.tap(find.text('France'));
        await tester.pumpAndSettle();
        expect(opened, ['https://connect.stripe.com/fixture']);
        expect(backend.to('POST', '$_methodsPath/stripe/refresh'), isEmpty);
        tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
        tester.binding.handleAppLifecycleStateChanged(
          AppLifecycleState.resumed,
        );
        await tester.pumpAndSettle();
        final l = L.of(tester.element(find.byType(PayoutMethodsScreen)));
        expect(find.text(l.payoutEurPendingVerificationBody), findsOneWidget);
        expect(find.text(l.payoutEurReadyBody), findsNothing);
        expect(
          backend.to('POST', '$_methodsPath/stripe/refresh'),
          hasLength(1),
        );
      },
    );

    testWidgets('profiles off keeps the saved choice and disallows writes', (
      tester,
    ) async {
      final backend = FakeBackend()
        ..on(
          'GET',
          '/api/payouts/methods',
          FakeResponse(
            200,
            payoutMethodsFixture(
              setupReason: 'payout_profiles_disabled',
              eurActions: [],
              dzdActions: [],
              options: [],
            ),
          ),
        );
      await pumpRouted(
        tester,
        const PayoutMethodsScreen(),
        container: containerFor(backend),
      );
      await tester.pumpAndSettle();
      expect(
        find.text('Payout setup is currently unavailable.'),
        findsOneWidget,
      );
      await showPayoutChoices(tester);
      expect(payoutChoice('Both'), findsOneWidget);
      expect(payoutChoice('Euros'), findsNothing);
      expect(backend.to('PATCH', '/api/payouts/methods'), isEmpty);
    });

    testWidgets('no legal countries leaves DZD as the only new choice', (
      tester,
    ) async {
      final backend = FakeBackend()
        ..on(
          'GET',
          '/api/payouts/methods',
          FakeResponse(
            200,
            payoutMethodsFixture(
              preference: null,
              country: null,
              countries: [],
              eurReason: 'stripe_connect_no_countries',
              eurActions: [],
              options: ['dzd_only'],
            ),
          ),
        );
      await pumpRouted(
        tester,
        const PayoutMethodsScreen(),
        container: containerFor(backend),
      );
      await tester.pumpAndSettle();
      await showPayoutChoices(tester);
      expect(payoutChoice('Euros'), findsNothing);
      expect(payoutChoice('Both'), findsNothing);
      expect(payoutChoice('Dinars'), findsOneWidget);
      expect(find.byType(SimpleDialog), findsNothing);
    });

    testWidgets('renders preferences, EUR card, and DZD card', (tester) async {
      final backend = FakeBackend();
      backend.on(
        'GET',
        '/api/payouts/methods',
        FakeResponse(200, payoutMethodsFixture()),
      );

      final container = containerFor(backend);
      await pumpRouted(
        tester,
        const PayoutMethodsScreen(),
        container: container,
      );
      await tester.pumpAndSettle();

      expect(find.text('How you get paid'), findsOneWidget);

      // Two ready accounts, each one line until it is opened.
      expect(find.text('Stripe, account in France'), findsOneWidget);
      expect(find.text('CCP, for an account in Algeria'), findsOneWidget);
      expect(find.text('Ready'), findsNWidgets(2));
      expect(find.text('Manage payout account'), findsNothing);
      expect(find.text('•••• 1234'), findsNothing);

      await openPayoutAccount(tester, 'Euros');
      expect(find.text('Manage payout account'), findsOneWidget);

      await openPayoutAccount(tester, 'Dinars');
      expect(find.text('•••• 1234'), findsOneWidget);
      expect(find.text('•••• 5678'), findsOneWidget);
      expect(find.text('Update payout information'), findsOneWidget);

      await showPayoutChoices(tester);
      expect(find.text('What senders can pay you in'), findsOneWidget);
      expect(payoutChoice('Euros'), findsOneWidget);
      expect(payoutChoice('Dinars'), findsOneWidget);
      expect(payoutChoice('Both'), findsOneWidget);
      expect(find.textContaining('Paid by card in euros'), findsOneWidget);
    });

    testWidgets('a running EUR action loads only its own button', (
      tester,
    ) async {
      final pending = Completer<FakeResponse>();
      final backend = FakeBackend()
        ..handle(
          'GET',
          _methodsPath,
          (_) => FakeResponse(
            200,
            payoutMethodsFixture(
              eurState: 'setup_required',
              eurActions: ['resume_eur_setup'],
            ),
          ),
        )
        ..handle(
          'POST',
          '$_methodsPath/stripe/onboarding',
          (_) => pending.future,
        );
      await pumpRouted(
        tester,
        const PayoutMethodsScreen(),
        container: containerFor(backend),
      );
      await tester.pumpAndSettle();

      AppButton button(String label) => tester.widget<AppButton>(
        find.ancestor(of: find.text(label), matching: find.byType(AppButton)),
      );
      await openPayoutAccount(tester, 'Dinars');
      final resume = find.text('Resume setup');
      await tester.ensureVisible(resume);
      await tester.pumpAndSettle();
      await tester.tap(resume);
      await tester.pump();

      final loading = tester.widget<AppButton>(
        find.byWidgetPredicate((w) => w is AppButton && w.isLoading),
      );
      expect(loading.label, 'Resume setup');
      final dzd = button('Update payout information');
      expect(dzd.isLoading, isFalse);
      expect(dzd.onPressed, isNotNull);

      // A DZD tap while the EUR call runs is ignored, not queued.
      await tester.tap(find.text('Update payout information'));
      await tester.pump();
      expect(find.byType(DzdSetupScreen), findsNothing);

      pending.complete(const FakeResponse(409, {'code': 'conflict'}));
      await tester.pumpAndSettle();
      expect(
        find.byWidgetPredicate((w) => w is AppButton && w.isLoading),
        findsNothing,
      );
    });

    testWidgets('selecting preference sends PATCH with exact wire fields', (
      tester,
    ) async {
      final backend = FakeBackend();
      backend.on(
        'GET',
        '/api/payouts/methods',
        FakeResponse(200, payoutMethodsFixture(preference: 'both')),
      );
      backend.on(
        'PATCH',
        '/api/payouts/methods',
        FakeResponse(200, payoutMethodsFixture(preference: 'eur_only')),
      );

      final container = containerFor(backend);
      await pumpRouted(
        tester,
        const PayoutMethodsScreen(),
        container: container,
      );
      await tester.pumpAndSettle();

      await showPayoutChoices(tester);
      await tester.tap(payoutChoice('Euros'));
      await tester.pumpAndSettle();

      final patches = backend.to('PATCH', '/api/payouts/methods');
      expect(patches, hasLength(1));
      expect(patches.first.body['preference'], 'eur_only');
      expect(patches.first.body['eur_revision'], 2);
      expect(patches.first.body['dzd_revision'], 1);
    });
  });

  group('DzdSetupScreen', () {
    for (final existing in [null, 'eur_only']) {
      testWidgets(
        'submits the DZD profile with $existing and accepts DZD separately',
        (tester) async {
          var profile = false;
          var accepted = false;
          final initialRevision = existing == null ? 0 : 1;
          final chosen = existing == null ? 'dzd_only' : 'both';
          Map<String, dynamic> methods() => payoutMethodsFixture(
            preference: accepted ? chosen : existing,
            dzdState: accepted
                ? 'pending_review'
                : profile
                ? 'inactive'
                : 'not_configured',
            dzdActions: [profile ? 'replace_dzd_profile' : 'configure_dzd'],
            dzdRevision: initialRevision + (profile ? 1 : 0),
            hasProfile: profile,
            reviewState: 'pending_review',
          );
          final backend = FakeBackend()
            ..handle('GET', _methodsPath, (_) => FakeResponse(200, methods()))
            ..handle('POST', _proofPath, (request) {
              expect(request.body.keys, contains('image__filename'));
              return const FakeResponse(201, {'reference': 'proof-fixture'});
            })
            ..handle('POST', _profilePath, (request) {
              expect(request.body, {
                'expected_revision': initialRevision,
                'first_name': 'Fixture',
                'last_name': 'Traveler',
                'ccp_number': '12345678',
                'ccp_key': '90',
                'rip': '00799999001234567890',
                'proof_reference': 'proof-fixture',
                'consent_policy': 'payout_profile_v1',
              });
              profile = true;
              return FakeResponse(201, {'mobile': methods()['dzd']});
            })
            ..handle('PATCH', _methodsPath, (request) {
              expect(profile, true);
              expect(request.body['preference'], chosen);
              expect(request.body['eur_revision'], 2);
              expect(request.body['dzd_revision'], initialRevision + 1);
              if (existing != null) expect(request.body['country'], 'FR');
              accepted = true;
              return FakeResponse(200, methods());
            });
          await pumpApp(
            tester,
            const PayoutMethodsScreen(focus: PayoutRail.manualDzd),
            routed: true,
            container: containerFor(backend),
            extraRoutes: [
              GoRoute(
                name: Routes.dzdProfileSetup,
                path: '/dzd-fixture',
                builder: (_, _) => const DzdSetupScreen(),
              ),
            ],
          );
          await tester.pumpAndSettle();
          final setup = find.text('Add my CCP account');
          await tester.ensureVisible(setup);
          await tester.tap(setup);
          await tester.pumpAndSettle();
          await _fillDzdCheque(tester);
          await _tapAndWaitForFile(
            tester,
            find.text('Send for checking'),
            () => profile,
          );
          expect(find.byType(DzdSetupScreen), findsNothing);
          expect(backend.to('PATCH', _methodsPath), isEmpty);
          expect(find.text('Cheque submitted for review.'), findsWidgets);
          expect(find.text('•••• 1234'), findsOneWidget);
          expect(find.text('•••• 5678'), findsOneWidget);
          expect(find.text('Paid'), findsNothing);
          if (existing != null) {
            expect(
              find.text('Your EUR choice will also apply to future payments.'),
              findsOneWidget,
            );
          }
          final consent = find.text('Accept DZD for future payments');
          await tester.ensureVisible(consent);
          await tester.pumpAndSettle();
          await tester.tap(consent);
          await tester.pumpAndSettle();
          expect(backend.to('PATCH', _methodsPath), hasLength(1));
          await tester.drag(find.byType(ListView), const Offset(0, 400));
          await tester.pumpAndSettle();
          expect(find.textContaining('being reviewed'), findsOneWidget);
          expect(find.text('Paid'), findsNothing);
        },
      );
    }

    testWidgets(
      'a failed upload keeps the form and a revision conflict requires a fresh read',
      (tester) async {
        var uploads = 0;
        var revision = 1;
        var refreshed = false;
        var saved = false;
        final backend = FakeBackend()
          ..handle('GET', _methodsPath, (_) {
            refreshed = revision == 7;
            return FakeResponse(
              200,
              payoutMethodsFixture(dzdRevision: revision),
            );
          })
          ..handle('POST', _proofPath, (_) {
            uploads++;
            if (uploads == 1) {
              return const FakeResponse(503, {
                'code': 'payout_evidence_unavailable',
              });
            }
            revision = 7;
            return FakeResponse(201, {'reference': 'proof-$uploads'});
          })
          ..handle('POST', _profilePath, (request) {
            if (uploads == 2) {
              expect(request.body['expected_revision'], 1);
              expect(refreshed, false);
              return const FakeResponse(400, {
                'code': 'payout_profile_invalid',
                'detail': 'Profile validation or revision check failed.',
              });
            }
            expect(refreshed, true);
            expect(request.body['expected_revision'], 7);
            expect(request.body['proof_reference'], 'proof-3');
            saved = true;
            return const FakeResponse(201, {});
          });
        await pumpRouted(
          tester,
          const DzdSetupScreen(),
          container: containerFor(backend),
        );
        await tester.pumpAndSettle();
        await _fillDzdCheque(tester);
        final submit = find.text('Send for checking');
        await _tapAndWaitForFile(tester, submit, () => uploads == 1);
        expect(backend.to('POST', _profilePath), isEmpty);
        expect(find.byType(DzdSetupScreen), findsOneWidget);
        expect(find.text('Fixture'), findsOneWidget);
        await tester.pump(const Duration(seconds: 6));
        await tester.pumpAndSettle();

        await _tapAndWaitForFile(tester, submit, () => refreshed);
        expect(backend.to('POST', _profilePath), hasLength(1));
        expect(
          find.textContaining('Your saved DZD information changed.'),
          findsOneWidget,
        );
        expect(find.text('Fixture'), findsOneWidget);

        await _tapAndWaitForFile(tester, submit, () => saved);
        expect(backend.to('POST', _profilePath), hasLength(2));
        expect(backend.to('PATCH', _methodsPath), isEmpty);
      },
    );

    testWidgets('has strictly six inputs and NO NIP field', (tester) async {
      final backend = FakeBackend();
      backend.on(
        'GET',
        '/api/payouts/methods',
        FakeResponse(200, payoutMethodsFixture()),
      );

      final container = containerFor(backend);
      await pumpRouted(
        tester,
        const DzdSetupScreen(),
        container: container,
        device: DeviceProfile.iphone,
      );
      await tester.pumpAndSettle();

      // Exactly 5 text fields (First name, Last name, CCP, Key, RIP)
      expect(find.byType(TextFormField), findsNWidgets(5));

      // Scroll to reveal cheque card
      await tester.drag(
        find.byType(SingleChildScrollView),
        const Offset(0, -600),
      );
      await tester.pumpAndSettle();
      expect(find.text('Photo of the full crossed cheque'), findsOneWidget);
      expect(
        find.text('Upload a clear photo of the full crossed cheque.'),
        findsOneWidget,
      );

      // Verify ABSOLUTELY NO NIP anywhere
      expect(find.textContaining('NIP', findRichText: true), findsNothing);
      expect(
        find.textContaining('National Identification', findRichText: true),
        findsNothing,
      );
      expect(
        find.textContaining('numéro d\'identification', findRichText: true),
        findsNothing,
      );
    });

    testWidgets(
      'displays mandated cheque copy in English, French, and Arabic',
      (tester) async {
        final backend = FakeBackend();
        backend.on(
          'GET',
          '/api/payouts/methods',
          FakeResponse(200, payoutMethodsFixture()),
        );

        // EN
        await pumpRouted(
          tester,
          const DzdSetupScreen(),
          container: containerFor(backend),
          device: DeviceProfile.iphone,
          locale: const Locale('en'),
        );
        await tester.pumpAndSettle();
        await tester.drag(
          find.byType(SingleChildScrollView),
          const Offset(0, -600),
        );
        await tester.pumpAndSettle();
        expect(find.text('Photo of the full crossed cheque'), findsOneWidget);
        expect(
          find.text('Upload a clear photo of the full crossed cheque.'),
          findsOneWidget,
        );

        // FR
        await pumpRouted(
          tester,
          const DzdSetupScreen(),
          container: containerFor(backend),
          device: DeviceProfile.iphone,
          locale: const Locale('fr'),
        );
        await tester.pumpAndSettle();
        await tester.drag(
          find.byType(SingleChildScrollView),
          const Offset(0, -600),
        );
        await tester.pumpAndSettle();
        expect(find.text('Photo du chèque barré complet'), findsOneWidget);
        expect(
          find.text('Téléversez une photo claire du chèque barré complet.'),
          findsOneWidget,
        );

        // AR
        await pumpRouted(
          tester,
          const DzdSetupScreen(),
          container: containerFor(backend),
          device: DeviceProfile.iphone,
          locale: const Locale('ar'),
        );
        await tester.pumpAndSettle();
        await tester.drag(
          find.byType(SingleChildScrollView),
          const Offset(0, -600),
        );
        await tester.pumpAndSettle();
        expect(find.text('صورة كاملة لشيك مُسطَّر'), findsOneWidget);
        expect(
          find.text('حمّل صورة واضحة وكاملة للشيك المُسطَّر.'),
          findsOneWidget,
        );
      },
    );

    testWidgets('validates required fields before submission', (tester) async {
      final backend = FakeBackend()
        ..on(
          'GET',
          '/api/payouts/methods',
          FakeResponse(200, payoutMethodsFixture()),
        );
      final container = containerFor(backend);
      await pumpRouted(
        tester,
        const DzdSetupScreen(),
        container: container,
        device: DeviceProfile.iphone,
      );
      await tester.pumpAndSettle();

      await tester.drag(
        find.byType(SingleChildScrollView),
        const Offset(0, -600),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Send for checking'));
      await tester.pumpAndSettle();

      expect(find.text('This is required'), findsWidgets);
      expect(backend.requests.where((r) => r.method == 'POST'), isEmpty);
    });
  });

  group('PayoutDetailScreen', () {
    const detail = '/api/payouts/po-ref-123';
    const confirm = '$detail/confirm-destination';
    const version = 'e0b8f808-c657-4b47-8bce-154a6ab89f4e';
    const mask = 'FR •••• 9876';
    const label = '\u2066$mask\u2069';

    Map<String, dynamic> replacement({bool confirmed = false}) => {
      ...payoutMobileFixture(
        rail: 'stripe_eur',
        displayState: 'needs_attention',
        blockingReason: 'payout_setup_required',
        availableActions: ['configure_eur'],
        dzdAmount: null,
        fxRateMicros: null,
      ),
      'destination_change': {
        'version_id': version,
        'expected_state_version': 14,
        'masked_destination': mask,
        'confirmed': confirmed,
      },
    };

    for (final language in ['en', 'ar', 'fr']) {
      testWidgets('confirm only the shown payout account in $language', (
        tester,
      ) async {
        final pending = Completer<FakeResponse>();
        final backend = FakeBackend()
          ..on('GET', detail, FakeResponse(200, replacement()))
          ..handle('POST', confirm, (_) => pending.future);
        await pumpRouted(
          tester,
          const PayoutDetailScreen(reference: 'po-ref-123'),
          container: _payoutDetailContainer(backend),
          device: const DeviceProfile(name: 'small', size: Size(360, 800)),
          locale: Locale(language),
        );
        await tester.pumpAndSettle();
        final l = L.of(tester.element(find.byType(PayoutDetailScreen)));
        expect(find.text(l.payoutDestinationQuestion(label)), findsOneWidget);
        expect(find.textContaining(version), findsNothing);
        expect(find.text(l.payoutActionSetupEur), findsNothing);
        final button = find.text(l.actionConfirm);
        await tester.tap(button);
        await tester.tap(button);
        await tester.pump();
        expect(
          find.byWidgetPredicate((w) => w is AppButton && w.isLoading),
          findsOneWidget,
        );
        final updated = FakeResponse(200, replacement(confirmed: true));
        backend.on('GET', detail, updated);
        pending.complete(updated);
        await tester.pumpAndSettle();
        expect(backend.to('POST', confirm).single.body, {
          'version_id': version,
          'expected_state_version': 14,
        });
        expect(find.text(l.payoutDestinationReview(label)), findsOneWidget);
        expect(find.text(l.payoutDestinationUnderReview), findsOneWidget);
        expect(find.text(l.payoutStatusNeedsAttention), findsNothing);
        expect(button, findsNothing);
        expect(tester.takeException(), isNull);
      });
    }

    testWidgets(
      'a stale destination refreshes without confirming another account',
      (tester) async {
        final backend = FakeBackend()
          ..on('GET', detail, FakeResponse(200, replacement()))
          ..on(
            'POST',
            confirm,
            const FakeResponse(409, {'code': 'payout_destination_changed'}),
          );
        await pumpRouted(
          tester,
          const PayoutDetailScreen(reference: 'po-ref-123'),
          container: _payoutDetailContainer(backend),
        );
        await tester.pumpAndSettle();
        final l = L.of(tester.element(find.byType(PayoutDetailScreen)));
        backend.on('GET', detail, FakeResponse(200, payoutMobileFixture()));
        await tester.tap(find.text(l.actionConfirm));
        await tester.pumpAndSettle();
        expect(find.text(l.payoutRevisionChanged), findsOneWidget);
        expect(find.textContaining(mask), findsNothing);
        expect(find.text(l.actionConfirm), findsNothing);
        expect(backend.to('POST', confirm), hasLength(1));
      },
    );

    for (final (rail, actions, label) in [
      (PayoutRail.manualDzd, ['configure_dzd'], 'Add my CCP account'),
      (PayoutRail.stripeEur, ['resume_eur_setup'], 'Resume setup'),
      (
        PayoutRail.manualDzd,
        ['replace_dzd_profile'],
        'Update payout information',
      ),
    ]) {
      testWidgets('opens the funded rail setup for ${actions.single}', (
        tester,
      ) async {
        final backend = FakeBackend()
          ..on(
            'GET',
            '/api/payouts/actionable',
            FakeResponse(
              200,
              payoutMobileFixture(
                reference: 'actionable',
                rail: rail.wire,
                displayState: 'needs_attention',
                blockingReason: 'payout_setup_required',
                availableActions: actions,
              ),
            ),
          )
          ..on(
            'GET',
            _methodsPath,
            FakeResponse(
              200,
              payoutMethodsFixture(eurActions: const ['resume_eur_setup']),
            ),
          );
        await pumpApp(
          tester,
          const PayoutDetailScreen(reference: 'actionable'),
          routed: true,
          container: _payoutDetailContainer(backend),
          extraRoutes: [
            GoRoute(
              name: Routes.dzdProfileSetup,
              path: '/dzd-fixture',
              builder: (_, _) => const DzdSetupScreen(),
            ),
            GoRoute(
              name: Routes.profilePayoutMethods,
              path: '/methods-fixture',
              builder: (_, state) => PayoutMethodsScreen(
                focus: PayoutRail.parse(state.uri.queryParameters['rail']),
              ),
            ),
          ],
        );
        await tester.pumpAndSettle();
        expect(find.textContaining('saved destination'), findsOneWidget);
        expect(find.textContaining('••••'), findsNothing);
        await tester.ensureVisible(find.text(label));
        await tester.tap(find.text(label));
        await tester.pumpAndSettle();
        if (rail == PayoutRail.manualDzd) {
          expect(find.byType(DzdSetupScreen), findsOneWidget);
        } else {
          expect(
            tester
                .widget<PayoutMethodsScreen>(find.byType(PayoutMethodsScreen))
                .focus,
            rail,
          );
        }
        expect(
          backend.requests.where((request) => request.method == 'POST'),
          isEmpty,
        );
      });
    }

    testWidgets('renders canonical EUR, snapshotted DZD, and rate formula', (
      tester,
    ) async {
      final backend = FakeBackend();
      backend.on(
        'GET',
        '/api/payouts/po-ref-123',
        FakeResponse(200, payoutMobileFixture()),
      );

      final container = _payoutDetailContainer(backend);
      await pumpRouted(
        tester,
        const PayoutDetailScreen(reference: 'po-ref-123'),
        container: container,
      );
      await tester.pumpAndSettle();

      // What arrives, then the canonical EUR and the frozen rate it came from.
      expect(find.textContaining('11,700'), findsOneWidget);
      expect(
        find.textContaining('€45 · Frozen rate: 1 EUR = 260 DZD'),
        findsOneWidget,
      );

      // Paid label
      expect(find.text('Paid to you'), findsOneWidget);

      // Destination row and reference
      expect(find.text('To your CCP account'), findsOneWidget);
      expect(find.text('CCP Transfer (DZD)'), findsOneWidget);
      expect(find.text('po-ref-123'), findsWidgets);
    });

    testWidgets('renders blocking reason when present', (tester) async {
      final backend = FakeBackend();
      backend.on(
        'GET',
        '/api/payouts/po-blocked',
        FakeResponse(
          200,
          payoutMobileFixture(
            reference: 'po-blocked',
            displayState: 'needs_attention',
            blockingReason: 'payout_profile_needs_attention',
          ),
        ),
      );

      final container = _payoutDetailContainer(backend);
      await pumpRouted(
        tester,
        const PayoutDetailScreen(reference: 'po-blocked'),
        container: container,
      );
      await tester.pumpAndSettle();

      expect(find.text('Needs attention'), findsWidgets);
      expect(find.text('Profile needs attention'), findsOneWidget);
    });
  });

  group('PayoutsScreen (History)', () {
    testWidgets('empty history stays available after a failed read and retry', (
      tester,
    ) async {
      var reads = 0;
      final backend = FakeBackend()
        ..handle(
          'GET',
          '/api/payouts',
          (_) => ++reads == 1
              ? const FakeResponse(503)
              : const FakeResponse(200, {
                  'count': 0,
                  'next': null,
                  'previous': null,
                  'results': [],
                }),
        );
      await pumpRouted(
        tester,
        const PayoutsScreen(),
        container: containerFor(backend),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Try again'));
      await tester.pumpAndSettle();
      expect(find.text('No payouts yet'), findsOneWidget);
      expect(find.text('Load more payouts'), findsNothing);
      expect(backend.to('GET', _methodsPath), isEmpty);
    });

    testWidgets('loads page two, retries it, and removes repeated rows', (
      tester,
    ) async {
      final backend = FakeBackend();
      final rows = payoutHistoryFixture()['results'] as List;
      int pageTwoCalls = 0;
      backend.handle('GET', '/api/payouts', (request) {
        if (request.query['page'] == 1) {
          return FakeResponse(200, {
            'next': 'https://example.test/api/payouts?page=2',
            'results': [rows.first],
          });
        }
        expect(request.query['page'], 2);
        pageTwoCalls++;
        return pageTwoCalls == 1
            ? const FakeResponse(503)
            : FakeResponse(200, {'results': rows});
      });
      await pumpRouted(
        tester,
        const PayoutsScreen(),
        container: containerFor(backend),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Load more payouts'));
      await tester.pumpAndSettle();
      // A row shows what arrives, in the currency it is paid in.
      expect(find.textContaining('11,700'), findsOneWidget);
      // No sum is drawn from a page of the history.
      expect(find.text('On its way to you'), findsNothing);
      expect(find.text('Paid to you so far'), findsNothing);
      await tester.tap(find.text('Try again'));
      await tester.pumpAndSettle();
      // Once complete, the sums stand around the rows, each row still once.
      expect(find.byType(ParcelThumb), findsNWidgets(2));
      expect(find.textContaining('11,700'), findsNWidgets(2));
      expect(find.text('On its way to you'), findsOneWidget);
      expect(find.textContaining('€30 after the 48 hours'), findsOneWidget);
      expect(find.text('€30'), findsNWidgets(2));
      expect(find.text('Load more payouts'), findsNothing);
      expect(pageTwoCalls, 2);
    });

    testWidgets('renders paginated payout history items', (tester) async {
      final backend = FakeBackend()
        ..on('GET', '/api/payouts', FakeResponse(200, payoutHistoryFixture()))
        ..on('GET', '/api/deals', const FakeResponse(200, <Object>[]));

      final container = containerFor(backend);
      await pumpRouted(tester, const PayoutsScreen(), container: container);
      await tester.pumpAndSettle();

      // On its way, under protection: euros only, dinars are never added.
      expect(find.text('On its way to you'), findsOneWidget);
      expect(find.text('€30 after the 48 hours'), findsOneWidget);
      expect(find.text('€30'), findsNWidgets(2));
      // One row per payout, each in the currency it settles in.
      expect(find.byType(ParcelThumb), findsNWidgets(2));
      expect(find.text('Paid Sep 3'), findsOneWidget);
      expect(find.text('Paid to you so far'), findsOneWidget);
      expect(find.textContaining('11,700'), findsNWidgets(2));
    });
  });

  group('DealDetailsScreen payout integration', () {
    testWidgets('renders payoutSummary in traveler delivery details', (
      tester,
    ) async {
      final backend = FakeBackend();
      final account = Account.fromJson(meFixture());

      final dealJson = {
        'id': 42,
        'public_reference': 'deal-42',
        'is_traveler': true,
        'is_sender': false,
        'state': 'delivered',
        'traveler_id': account.id,
        'sender_id': 99,
        'delivery_confirmed_at': '2026-09-01T12:00:00Z',
        'handover': {
          'is_pickup_confirmed': true,
          'is_delivery_confirmed': true,
          'delivery_confirmed_at': '2026-09-01T12:00:00Z',
          'can_reveal_delivery_code': false,
          'traveler_can_view_delivery_code': false,
        },
        'protection': {
          'protection_ends_at': '2026-09-03T12:00:00Z',
          'is_frozen': false,
        },
        'payout_summary': payoutMobileFixture(
          reference: 'po-delivery-42',
          dealId: 42,
          displayState: 'ready',
          amountEurCents: 4500,
        ),
      };

      backend.on('GET', '/api/deals/42', FakeResponse(200, dealJson));

      final store = FakeTokenStore();
      final container = ProviderContainer(
        overrides: [
          tokenStoreProvider.overrideWithValue(store),
          sessionCoreProvider.overrideWithValue(backend.session),
          fakeApiClient(backend),
          sessionProvider.overrideWith(() => _FixedSession(account)),
        ],
      );
      await pumpRouted(
        tester,
        const DealDetailsScreen(dealId: 42),
        container: container,
      );
      // Pump frame without hanging on periodic countdown timer
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      // Payout section rendered inside "All the steps"
      await tester.tap(find.byKey(const ValueKey('deal-all-steps')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      await tester.scrollUntilVisible(
        find.text('View payout'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('Payout'), findsWidgets);
      expect(find.text('Payout ready'), findsOneWidget);
      expect(find.text('€45'), findsWidgets);
      expect(find.text('View payout'), findsOneWidget);
    });
  });

  group('Payout notifications and deep-linking', () {
    test('notification parsing and destinations for all payout states', () {
      final states = [
        ('eligible', 'po-ref-1'),
        ('processing', 'po-ref-2'),
        ('sent', 'po-ref-3'),
        ('paid', 'po-ref-4'),
        ('returned', 'po-ref-5'),
        ('needs_attention', 'po-ref-6'),
      ];

      for (final (event, ref) in states) {
        final notif = AppNotification.fromJson({
          'id': 1,
          'channel': 'payout.status_changed',
          'payload': {'event': event, 'payout_reference': ref, 'deal_id': 42},
        });

        expect(notif.channel, NotificationChannel.payoutStatusChanged);
        expect(notif.destination, isA<OpenPayoutDetail>());
        expect((notif.destination as OpenPayoutDetail).reference, ref);
      }
    });

    test('profile notification destinations map to payout methods', () {
      for (final profileEvent in [
        'profile_ready',
        'profile_needs_attention',
        'bank_changed',
        'requirements_needed',
        'requirements_deadline_7d',
        'requirements_deadline_1d',
        'payouts_paused',
      ]) {
        final notif = AppNotification.fromJson({
          'id': 2,
          'channel': 'payout.status_changed',
          'payload': {
            'event': profileEvent,
            'message_key': 'payout.$profileEvent',
          },
        });

        expect(notif.destination, isA<OpenPayoutMethods>());
      }
    });

    test(
      'deal fallback deep-link works where defined when payout_reference is absent',
      () {
        final notif = AppNotification.fromJson({
          'id': 3,
          'channel': 'payout.status_changed',
          'payload': {'deal_id': 42},
        });

        expect(notif.destination, isA<OpenDeal>());
        expect((notif.destination as OpenDeal).dealId, 42);
      },
    );

    test(
      'fallback to payout methods when neither reference, profile event nor deal is present',
      () {
        final notif = AppNotification.fromJson({
          'id': 4,
          'channel': 'payout.status_changed',
          'payload': const {},
        });

        expect(notif.destination, isA<OpenPayoutMethods>());
      },
    );

    test('pushLocation routes payout notifications correctly', () {
      // Payout reference deep-links to payout detail (even if deal_id is present)
      expect(
        pushLocation({
          'channel': 'payout.status_changed',
          'payout_reference': 'po-ref-detail',
          'deal_id': '42',
        }),
        '/payouts/po-ref-detail',
      );

      // Payout account events deep-link to payout methods
      for (final event in [
        'profile_ready',
        'profile_needs_attention',
        'bank_changed',
        'requirements_needed',
        'requirements_deadline_7d',
        'requirements_deadline_1d',
        'payouts_paused',
      ]) {
        expect(
          pushLocation({'channel': 'payout.status_changed', 'event': event}),
          '/profile/payout-methods',
          reason: event,
        );
      }

      // Deal fallback deep-link works when no payout_reference is present
      expect(
        pushLocation({'channel': 'payout.status_changed', 'deal_id': '42'}),
        '/deals/42',
      );

      // Generic fallback
      expect(
        pushLocation({'channel': 'payout.status_changed'}),
        '/profile/payouts',
      );
    });
  });

  group('Arabic RTL widget layout', () {
    testWidgets(
      'PayoutMethodsScreen renders cleanly in Arabic RTL without overflow',
      (tester) async {
        final backend = FakeBackend();
        backend.on(
          'GET',
          '/api/payouts/methods',
          FakeResponse(200, payoutMethodsFixture()),
        );

        await pumpRouted(
          tester,
          const PayoutMethodsScreen(),
          container: containerFor(backend),
          device: DeviceProfile.iphone,
          locale: const Locale('ar'),
        );
        await tester.pumpAndSettle();

        // RTL directionality verified
        expect(
          Directionality.of(tester.element(find.byType(PayoutMethodsScreen))),
          TextDirection.rtl,
        );

        expect(find.text('كيف تستلم أموالك'), findsOneWidget);
        expect(find.text('Stripe، حساب في فرنسا'), findsOneWidget);
        expect(find.text('CCP، لحساب في الجزائر'), findsOneWidget);

        await openPayoutAccount(tester, 'الدينار');
        expect(find.text('•••• 1234'), findsOneWidget);
        expect(find.text('•••• 5678'), findsOneWidget);
      },
    );

    testWidgets(
      'PayoutDetailScreen renders cleanly in Arabic RTL with readable EUR and DZD',
      (tester) async {
        final backend = FakeBackend();
        backend.on(
          'GET',
          '/api/payouts/po-ref-123',
          FakeResponse(200, payoutMobileFixture()),
        );

        await pumpRouted(
          tester,
          const PayoutDetailScreen(reference: 'po-ref-123'),
          container: _payoutDetailContainer(backend),
          device: DeviceProfile.iphone,
          locale: const Locale('ar'),
        );
        await tester.pumpAndSettle();

        // RTL directionality verified
        expect(
          Directionality.of(tester.element(find.byType(PayoutDetailScreen))),
          TextDirection.rtl,
        );

        // EUR and DZD amounts readable
        expect(find.textContaining('45'), findsWidgets);
        expect(find.textContaining('700'), findsOneWidget);
        expect(find.text('po-ref-123'), findsWidgets);
      },
    );
  });
}
