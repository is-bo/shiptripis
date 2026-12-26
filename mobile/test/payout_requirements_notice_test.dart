/// Tests and 360 px screenshots for the EUR payout requirements notice.
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shiptrip/core/format/locale_formats.dart';
import 'package:shiptrip/design/components/primitives.dart';
import 'package:shiptrip/design/components/status.dart';
import 'package:shiptrip/domain/payout.dart';
import 'package:shiptrip/features/profile/payout_methods_screen.dart';
import 'package:shiptrip/l10n/app_localizations.dart';
import 'package:url_launcher_platform_interface/link.dart';
import 'package:url_launcher_platform_interface/url_launcher_platform_interface.dart';

import 'support/fake_api.dart';
import 'support/harness.dart';
import 'support/ux_screenshots.dart';

class _FakeBrowser extends UrlLauncherPlatform {
  final opened = <(String, PreferredLaunchMode)>[];

  @override
  LinkDelegate? get linkDelegate => null;

  @override
  Future<bool> supportsMode(PreferredLaunchMode mode) async =>
      mode == PreferredLaunchMode.inAppBrowserView;

  @override
  Future<bool> launchUrl(String url, LaunchOptions options) async {
    opened.add((url, options.mode));
    return true;
  }
}

Map<String, dynamic> _methodsPayload({
  String eurState = 'setup_required',
  List<String> eurActions = const ['refresh', 'manage_eur', 'resume_eur_setup'],
  Map<String, dynamic>? requirements,
  bool dzdSupported = false,
}) => {
  'contract_version': 'f1.v1',
  'preference': 'eur_only',
  'preference_required': false,
  'revisions': {'EUR': 2, 'DZD': 0},
  'setup': {
    'available': true,
    'unavailable_reason': null,
    'preference_options': ['eur_only'],
  },
  'available_actions': eurActions,
  'eur': {
    'state': eurState,
    'ready': eurState == 'ready',
    'supported': true,
    'rail': 'stripe_connect',
    'country': 'FR',
    'country_supported': true,
    'account_country': 'FR',
    'selectable': true,
    'unavailable_reason': null,
    'available_actions': eurActions,
    'supported_countries': ['FR', 'DE', 'ES'],
    'manual_countries': <String>[],
    'requirements':
        requirements ??
        const {
          'items': <Map<String, dynamic>>[],
          'deadline': null,
          'payouts_paused': false,
        },
  },
  'dzd': {
    'state': 'not_configured',
    'ready': false,
    'supported': dzdSupported,
    'selectable': false,
    'country': 'DZ',
    'unavailable_reason': dzdSupported ? null : 'payout_dzd_unavailable',
    'profile': null,
    'available_actions': <String>[],
  },
};

String _itemText(L l, String code) => switch (code) {
  'name' => l.payoutReqItemName,
  'birth_date' => l.payoutReqItemBirthDate,
  'address' => l.payoutReqItemAddress,
  'phone' => l.payoutReqItemPhone,
  'email' => l.payoutReqItemEmail,
  'id_number' => l.payoutReqItemIdNumber,
  'id_document' => l.payoutReqItemIdDocument,
  'address_document' => l.payoutReqItemAddressDocument,
  'selfie_check' => l.payoutReqItemSelfieCheck,
  'bank_account' => l.payoutReqItemBankAccount,
  'agreement' => l.payoutReqItemAgreement,
  'business_details' => l.payoutReqItemBusinessDetails,
  _ => l.payoutReqItemOther,
};

String _problemText(L l, String code) => switch (code) {
  'unreadable' => l.payoutReqProblemUnreadable,
  'expired' => l.payoutReqProblemExpired,
  'does_not_match' => l.payoutReqProblemDoesNotMatch,
  'missing' => l.payoutReqProblemMissing,
  'not_accepted' => l.payoutReqProblemNotAccepted,
  _ => l.payoutReqProblemOther,
};

const _allItemCodes = [
  'name',
  'birth_date',
  'address',
  'phone',
  'email',
  'id_number',
  'id_document',
  'address_document',
  'selfie_check',
  'bank_account',
  'agreement',
  'business_details',
  'other',
];

const _allProblemCodes = [
  'unreadable',
  'expired',
  'does_not_match',
  'missing',
  'not_accepted',
  'other',
];

const _phone360 = DeviceProfile(name: '360x780', size: Size(360, 780));
const _phone360x2 = DeviceProfile(
  name: '360x780 @2x',
  size: Size(360, 780),
  textScale: 2.0,
);

void main() {
  setUpAll(LocaleFormats.ensureInitialized);
  loadUxScreenshotFonts();

  group('PayoutRequirements parsing', () {
    test('parses valid payload and maps unknown codes to other', () {
      final req = PayoutRequirements.fromJson({
        'items': [
          {'code': 'id_document', 'problem': 'unreadable'},
          {'code': 'brand_new_code', 'problem': 'brand_new_problem'},
          {'code': 123, 'problem': null},
          {'code': 'address', 'problem': ''},
          {'code': 'phone', 'problem': 42},
          'ignore-me',
        ],
        'deadline': '2027-01-14T12:00:00Z',
        'payouts_paused': true,
      });
      expect(req.items, hasLength(5));
      expect(req.items[0].code, PayoutRequirementItemCode.idDocument);
      expect(req.items[0].problem, PayoutRequirementProblemCode.unreadable);
      expect(req.items[1].code, PayoutRequirementItemCode.other);
      expect(req.items[1].problem, PayoutRequirementProblemCode.other);
      expect(req.items[2].code, PayoutRequirementItemCode.other);
      expect(req.items[2].problem, isNull);
      expect(req.items[3].code, PayoutRequirementItemCode.address);
      expect(req.items[3].problem, isNull);
      expect(req.items[4].code, PayoutRequirementItemCode.phone);
      expect(req.items[4].problem, PayoutRequirementProblemCode.other);
      expect(req.deadline, isNotNull);
      expect(req.payoutsPaused, isTrue);
    });

    test('handles missing or malformed requirements safely and strictly', () {
      for (final raw in [null, 'bad', 12, <Object>[]]) {
        final req = PayoutRequirements.fromJson(raw);
        expect(req.items, isEmpty);
        expect(req.deadline, isNull);
        expect(req.payoutsPaused, isFalse);
      }
      final strictBool = PayoutRequirements.fromJson({
        'items': 'not-a-list',
        'deadline': 'not-a-date',
        'payouts_paused': 'true',
      });
      expect(strictBool.items, isEmpty);
      expect(strictBool.deadline, isNull);
      expect(strictBool.payoutsPaused, isFalse);
    });
  });

  group('EUR requirements notice', () {
    for (final lang in ['en', 'fr', 'ar']) {
      testWidgets(
        'renders every item code and problem code cleanly in $lang at 360 px',
        (tester) async {
          final locale = Locale(lang);
          final items = [
            for (var i = 0; i < _allItemCodes.length; i++)
              {
                'code': _allItemCodes[i],
                'problem': i < _allProblemCodes.length
                    ? _allProblemCodes[i]
                    : null,
              },
            {'code': 'unknown_future_item', 'problem': 'unknown_future_err'},
          ];
          final backend = FakeBackend()
            ..handle(
              'GET',
              '/api/payouts/methods',
              (_) => FakeResponse(
                200,
                _methodsPayload(
                  eurState: 'setup_required',
                  eurActions: ['refresh', 'manage_eur', 'resume_eur_setup'],
                  requirements: {
                    'items': items,
                    'deadline': '2027-01-14T12:00:00Z',
                    'payouts_paused': false,
                  },
                ),
              ),
            );
          await pumpRouted(
            tester,
            const PayoutMethodsScreen(),
            container: containerFor(backend),
            device: _phone360,
            locale: locale,
          );
          await tester.pumpAndSettle();

          final context = tester.element(find.byType(PayoutMethodsScreen));
          final l = L.of(context);
          if (lang == 'ar') {
            expect(Directionality.of(context), TextDirection.rtl);
          }

          expect(find.text(l.payoutMethodAttention), findsOneWidget);
          expect(find.text(l.payoutMethodNotSetUp), findsNothing);
          expect(find.text(l.payoutEurSetupRequiredBody), findsNothing);

          final notice = tester.widget<InfoNotice>(find.byType(InfoNotice));
          expect(notice.tone, StatusTone.action);
          expect(notice.title, l.payoutReqTitle);
          expect(notice.title, isNot(l.payoutReqPausedNotice));
          expect(notice.message, isNot(contains(l.payoutReqPausedNotice)));

          for (var i = 0; i < _allItemCodes.length; i++) {
            final expected = i < _allProblemCodes.length
                ? l.payoutReqItemWithProblem(
                    _itemText(l, _allItemCodes[i]),
                    _problemText(l, _allProblemCodes[i]),
                  )
                : _itemText(l, _allItemCodes[i]);
            expect(notice.message, contains(expected));
          }
          expect(
            notice.message,
            contains(
              l.payoutReqItemWithProblem(
                l.payoutReqItemOther,
                l.payoutReqProblemOther,
              ),
            ),
          );
          final deadlineText = l.payoutReqBeforeDeadline(
            LocaleFormats.dayFullMonth(
              locale,
              DateTime.parse('2027-01-14T12:00:00Z').toLocal(),
            ),
          );
          expect(notice.message, contains(deadlineText));
          if (lang == 'ar') {
            expect(deadlineText, contains('جانفي'));
            expect(deadlineText, contains('14'));
          }

          // Exactly one primary button, labelled "Add the missing information".
          final primary = tester.widgetList<AppButton>(
            find.byWidgetPredicate(
              (w) => w is AppButton && w.variant == AppButtonVariant.primary,
            ),
          );
          expect(primary.map((b) => b.label), [l.payoutActionAddMissingInfo]);
          expect(find.text(l.payoutActionManageEur), findsNothing);
          expect(find.text(l.payoutActionResumeEur), findsNothing);
        },
      );
    }

    testWidgets(
      'paused setup_required notice uses danger style, Needs a fix badge, and opens onboarding on tap',
      (tester) async {
        final browser = _FakeBrowser();
        final previous = UrlLauncherPlatform.instance;
        UrlLauncherPlatform.instance = browser;
        addTearDown(() => UrlLauncherPlatform.instance = previous);
        final backend = FakeBackend()
          ..handle(
            'GET',
            '/api/payouts/methods',
            (_) => FakeResponse(
              200,
              _methodsPayload(
                eurState: 'setup_required',
                eurActions: ['refresh', 'manage_eur', 'resume_eur_setup'],
                requirements: {
                  'items': [
                    {'code': 'id_document', 'problem': 'unreadable'},
                  ],
                  'deadline': null,
                  'payouts_paused': true,
                },
              ),
            ),
          )
          ..handle(
            'POST',
            '/api/payouts/methods/stripe/onboarding',
            (_) => const FakeResponse(201, {
              'onboarding_url': 'https://wassla.eu/payouts/stripe/setup',
            }),
          );
        await pumpRouted(
          tester,
          const PayoutMethodsScreen(),
          container: containerFor(backend),
          device: _phone360x2,
          locale: const Locale('ar'),
        );
        await tester.pumpAndSettle();

        final context = tester.element(find.byType(PayoutMethodsScreen));
        final l = L.of(context);
        expect(find.text(l.payoutMethodAttention), findsOneWidget);
        expect(find.text(l.payoutMethodNotSetUp), findsNothing);
        expect(find.text(l.payoutEurSetupRequiredBody), findsNothing);

        final notice = tester.widget<InfoNotice>(find.byType(InfoNotice));
        expect(notice.tone, StatusTone.bad);
        expect(notice.title, l.payoutReqPausedNotice);
        expect(notice.message, contains(l.payoutReqTitle));
        expect(
          notice.message,
          contains(
            l.payoutReqItemWithProblem(
              l.payoutReqItemIdDocument,
              l.payoutReqProblemUnreadable,
            ),
          ),
        );
        expect(notice.message, isNot(contains('Before')));
        expect(tester.takeException(), isNull);

        // Exactly one primary button.
        final primary = tester.widgetList<AppButton>(
          find.byWidgetPredicate(
            (w) => w is AppButton && w.variant == AppButtonVariant.primary,
          ),
        );
        expect(primary.map((b) => b.label), [l.payoutActionAddMissingInfo]);

        await tester.tap(find.text(l.payoutActionAddMissingInfo));
        await tester.pumpAndSettle();
        expect(
          backend.to('POST', '/api/payouts/methods/stripe/onboarding'),
          hasLength(1),
        );
        expect(browser.opened, [
          (
            'https://wassla.eu/payouts/stripe/setup',
            PreferredLaunchMode.inAppBrowserView,
          ),
        ]);
      },
      variant: TargetPlatformVariant.only(TargetPlatform.android),
    );

    testWidgets(
      'nothing due leaves ready card folded with no requirements notice',
      (tester) async {
        final backend = FakeBackend()
          ..handle(
            'GET',
            '/api/payouts/methods',
            (_) => FakeResponse(
              200,
              _methodsPayload(
                eurState: 'ready',
                eurActions: ['refresh', 'manage_eur'],
              ),
            ),
          );
        await pumpRouted(
          tester,
          const PayoutMethodsScreen(),
          container: containerFor(backend),
          device: _phone360,
        );
        await tester.pumpAndSettle();

        expect(find.byType(InfoNotice), findsNothing);
        expect(find.text('Add the missing information'), findsNothing);
        expect(find.text('Manage payout account'), findsNothing);
      },
    );

    testWidgets('ready account with future items stays open with notice', (
      tester,
    ) async {
      final backend = FakeBackend()
        ..handle(
          'GET',
          '/api/payouts/methods',
          (_) => FakeResponse(
            200,
            _methodsPayload(
              eurState: 'ready',
              eurActions: ['refresh', 'manage_eur'],
              requirements: {
                'items': [
                  {'code': 'address_document', 'problem': null},
                ],
                'deadline': '2027-01-14T12:00:00Z',
                'payouts_paused': false,
              },
            ),
          ),
        );
      await pumpRouted(
        tester,
        const PayoutMethodsScreen(),
        container: containerFor(backend),
        device: _phone360,
      );
      await tester.pumpAndSettle();

      final notice = tester.widget<InfoNotice>(find.byType(InfoNotice));
      expect(notice.tone, StatusTone.action);
      expect(notice.message, contains('Proof of address'));
      expect(notice.message, contains('Before January 14'));
      expect(
        find.text('Your EUR account is verified and ready to receive payouts.'),
        findsNothing,
      );
      expect(find.text('Add the missing information'), findsOneWidget);
    });

    testWidgets('hides a deadline that is already in the past', (tester) async {
      final past = DateTime.now().toUtc().subtract(const Duration(days: 6));
      final backend = FakeBackend()
        ..handle(
          'GET',
          '/api/payouts/methods',
          (_) => FakeResponse(
            200,
            _methodsPayload(
              eurState: 'setup_required',
              eurActions: ['refresh', 'manage_eur', 'resume_eur_setup'],
              requirements: {
                'items': [
                  {'code': 'id_document', 'problem': 'expired'},
                ],
                'deadline': past.toIso8601String(),
                'payouts_paused': true,
              },
            ),
          ),
        );
      await pumpRouted(
        tester,
        const PayoutMethodsScreen(),
        container: containerFor(backend),
        device: _phone360,
      );
      await tester.pumpAndSettle();

      final notice = tester.widget<InfoNotice>(find.byType(InfoNotice));
      expect(notice.message, contains('Photo of your ID: expired'));
      expect(notice.message, isNot(contains('Before ')));
    });

    testWidgets(
      'setup_required with empty items keeps unfinished setup state and copy',
      (tester) async {
        final backend = FakeBackend()
          ..handle(
            'GET',
            '/api/payouts/methods',
            (_) => FakeResponse(
              200,
              _methodsPayload(
                eurState: 'setup_required',
                eurActions: ['refresh', 'resume_eur_setup'],
              ),
            ),
          );
        await pumpRouted(
          tester,
          const PayoutMethodsScreen(),
          container: containerFor(backend),
          device: _phone360,
        );
        await tester.pumpAndSettle();

        expect(find.byType(InfoNotice), findsNothing);
        expect(find.text('Not set up'), findsOneWidget);
        expect(find.text('Needs a fix'), findsNothing);
        expect(
          find.text('Finish setting up your payout account to get paid.'),
          findsOneWidget,
        );
        expect(find.text('Add the missing information'), findsNothing);
      },
    );

    testWidgets(
      'setup_required with items and not paused shows Needs a fix badge and action notice',
      (tester) async {
        final backend = FakeBackend()
          ..handle(
            'GET',
            '/api/payouts/methods',
            (_) => FakeResponse(
              200,
              _methodsPayload(
                eurState: 'setup_required',
                eurActions: ['refresh', 'manage_eur', 'resume_eur_setup'],
                requirements: {
                  'items': [
                    {'code': 'id_document', 'problem': 'missing'},
                  ],
                  'deadline': '2027-01-14T12:00:00Z',
                  'payouts_paused': false,
                },
              ),
            ),
          );
        await pumpRouted(
          tester,
          const PayoutMethodsScreen(),
          container: containerFor(backend),
          device: _phone360,
        );
        await tester.pumpAndSettle();

        expect(find.text('Needs a fix'), findsOneWidget);
        expect(find.text('Not set up'), findsNothing);
        expect(
          find.text('Finish setting up your payout account to get paid.'),
          findsNothing,
        );
        final notice = tester.widget<InfoNotice>(find.byType(InfoNotice));
        expect(notice.tone, StatusTone.action);
        expect(notice.message, contains('Photo of your ID'));
        expect(notice.message, contains('Before January 14'));
        final primary = tester.widgetList<AppButton>(
          find.byWidgetPredicate(
            (w) => w is AppButton && w.variant == AppButtonVariant.primary,
          ),
        );
        expect(primary.map((b) => b.label), ['Add the missing information']);
      },
    );

    testWidgets('screenshots at 360 px light and dark, EN and AR', (
      tester,
    ) async {
      final scenarios = [
        (
          'ready',
          _methodsPayload(
            eurState: 'ready',
            eurActions: ['refresh', 'manage_eur'],
          ),
        ),
        (
          'info-needed',
          _methodsPayload(
            eurState: 'ready',
            eurActions: ['refresh', 'manage_eur'],
            requirements: {
              'items': [
                {'code': 'id_document', 'problem': 'unreadable'},
                {'code': 'address_document', 'problem': null},
              ],
              'deadline': '2027-01-14T12:00:00Z',
              'payouts_paused': false,
            },
          ),
        ),
        (
          'setup-info',
          _methodsPayload(
            eurState: 'setup_required',
            eurActions: ['refresh', 'manage_eur', 'resume_eur_setup'],
            requirements: {
              'items': [
                {'code': 'id_document', 'problem': 'unreadable'},
                {'code': 'address_document', 'problem': null},
              ],
              'deadline': '2027-01-14T12:00:00Z',
              'payouts_paused': false,
            },
          ),
        ),
        (
          'paused',
          _methodsPayload(
            eurState: 'setup_required',
            eurActions: ['refresh', 'manage_eur', 'resume_eur_setup'],
            requirements: {
              'items': [
                {'code': 'id_document', 'problem': 'expired'},
                {'code': 'bank_account', 'problem': 'does_not_match'},
              ],
              'deadline': '2027-01-14T12:00:00Z',
              'payouts_paused': true,
            },
          ),
        ),
      ];

      for (final (name, payload) in scenarios) {
        for (final lang in ['en', 'ar']) {
          for (final brightness in [Brightness.light, Brightness.dark]) {
            final boundary = GlobalKey();
            final backend = FakeBackend()
              ..handle(
                'GET',
                '/api/payouts/methods',
                (_) => FakeResponse(200, payload),
              );
            await pumpApp(
              tester,
              const PayoutMethodsScreen(),
              container: containerFor(backend),
              device: _phone360,
              locale: Locale(lang),
              brightness: brightness,
              routed: true,
              captureBoundary: boundary,
            );
            await tester.pumpAndSettle();
            expect(tester.takeException(), isNull);
            final theme = brightness == Brightness.light ? 'light' : 'dark';
            await saveUxScreenshot(
              tester,
              boundary,
              'payout-$name-$lang-$theme',
            );
          }
        }
      }
    });
  });
}
