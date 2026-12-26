/// Manual EUR payout setup: country choice, status card, form and validation.
library;

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart' show XFile;
import 'package:shiptrip/app/router.dart';
import 'package:shiptrip/core/session/pending_pick_store.dart';
import 'package:shiptrip/core/session/session.dart';
import 'package:shiptrip/features/profile/eur_manual_setup_screen.dart';
import 'package:shiptrip/features/profile/payout_methods_screen.dart';
import 'package:shiptrip/l10n/app_localizations.dart';
import 'package:url_launcher_platform_interface/link.dart';
import 'package:url_launcher_platform_interface/url_launcher_platform_interface.dart';

import 'support/fake_api.dart';
import 'support/harness.dart';
import 'support/payout_choice.dart';
import 'phase8fh6b_payout_screens_test.dart' show payoutMethodsFixture;

const _methodsPath = '/api/payouts/methods';
const _proofPath = '/api/payouts/proofs';
const _eurManualPath = '/api/payouts/profiles/eur-manual';

/// The phone's browser: records what was opened.
class _FakeBrowser extends UrlLauncherPlatform {
  final opened = <String>[];

  @override
  LinkDelegate? get linkDelegate => null;

  @override
  Future<bool> supportsMode(PreferredLaunchMode mode) async => true;

  @override
  Future<bool> launchUrl(String url, LaunchOptions options) async {
    opened.add(url);
    return true;
  }
}

Map<String, dynamic> manualMethods({
  String? preference = 'eur_only',
  String eurState = 'setup_required',
  String? country = 'AE',
  List<String> eurActions = const ['configure_eur_manual'],
  Map<String, dynamic>? profile,
  String? unavailableReason,
  List<String> options = const ['eur_only', 'dzd_only', 'both'],
  bool manual = true,
}) {
  final base = payoutMethodsFixture(
    preference: preference,
    eurState: eurState,
    eurActions: eurActions,
    dzdActions: const [],
    country: country,
    countries: const ['FR'],
    options: options,
    hasProfile: false,
    eurReason: unavailableReason,
  );
  final eur = Map<String, dynamic>.from(base['eur'] as Map);
  eur['rail'] = manual ? 'manual' : 'stripe_connect';
  eur['manual_countries'] = manual
      ? const ['AE', 'TR', 'CN', 'QA', 'SA', 'MA', 'TN']
      : const <String>[];
  if (profile != null) eur['profile'] = profile;
  base['eur'] = eur;
  return base;
}

Future<void> _pickDocument(WidgetTester tester) async {
  final path = File('assets/branding/wassla-symbol-navy.png').absolute.path;
  final channel = MethodChannel('plugins.flutter.io/image_picker');
  final messenger = tester.binding.defaultBinaryMessenger;
  messenger.setMockMethodCallHandler(channel, (_) async => path);
  addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
  final picker = find.text('Bank statement');
  await tester.ensureVisible(picker);
  await tester.pumpAndSettle();
  await tester.tap(picker);
  await tester.pumpAndSettle();
  await tester.tap(find.text('From gallery'));
  await tester.pumpAndSettle();
}

/// A valid PDF's bytes: the `%PDF-` prefix and well over 16 bytes.
Uint8List _pdfBytes() =>
    Uint8List.fromList('%PDF-1.4 bank statement fixture'.codeUnits);

/// One byte past the 8 MiB limit the screen enforces before reading.
Uint8List _oversizedPdfBytes() {
  final bytes = Uint8List(8 * 1024 * 1024 + 1);
  bytes.setAll(0, '%PDF-'.codeUnits);
  return bytes;
}

/// A container like [containerFor], with the bank-document PDF chooser
/// replaced so no real file dialog opens.
ProviderContainer _containerWithPdfPicker(
  FakeBackend backend,
  Future<XFile?> Function() picker,
) => ProviderContainer(
  overrides: [
    tokenStoreProvider.overrideWithValue(FakeTokenStore()),
    sessionCoreProvider.overrideWithValue(backend.session),
    fakeApiClient(backend),
    pendingPickStoreProvider.overrideWithValue(FakePendingPickStore()),
    eurBankPdfPickerProvider.overrideWithValue(picker),
  ],
);

/// Opens the document source sheet and chooses a PDF, naming the action and
/// label from the screen's locale.
Future<void> _choosePdf(WidgetTester tester, {bool replace = false}) async {
  final l = L.of(tester.element(find.byType(EurManualSetupScreen)));
  final button = find.text(
    replace ? l.payoutEurManualDocumentReplace : l.payoutEurManualDocumentTitle,
  );
  await tester.ensureVisible(button);
  await tester.pumpAndSettle();
  await tester.tap(button);
  await tester.pumpAndSettle();
  await tester.tap(find.text(l.payoutEurManualPickPdf));
  await tester.pumpAndSettle();
}

/// Fills the five bank-detail fields with valid values.
Future<void> _fillBankDetails(WidgetTester tester) async {
  final fields = find.byType(TextFormField);
  for (final (index, value) in [
    (0, 'Fixture'),
    (1, 'Traveler'),
    (2, 'AE07 0331 2345 6789 0123 456'),
    (3, 'TESTAEAD'),
    (4, 'Fixture Bank'),
  ]) {
    await tester.ensureVisible(fields.at(index));
    await tester.enterText(fields.at(index), value);
  }
}

void main() {
  testWidgets(
    'manual EUR card shows review status, last four and update action',
    (tester) async {
      final backend = FakeBackend()
        ..on(
          'GET',
          _methodsPath,
          FakeResponse(
            200,
            manualMethods(
              eurState: 'pending_review',
              eurActions: const ['replace_eur_manual_profile'],
              profile: const {
                'reference': 'p-1',
                'review_state': 'pending_review',
                'iban_last_four': '4567',
                'bank_country': 'AE',
                'submitted_at': '2026-12-16T10:00:00Z',
              },
            ),
          ),
        );
      await pumpApp(
        tester,
        const PayoutMethodsScreen(),
        routed: true,
        container: containerFor(backend),
        extraRoutes: [
          GoRoute(
            name: Routes.eurManualProfileSetup,
            path: '/eur-manual-fixture',
            builder: (_, _) => const EurManualSetupScreen(),
          ),
        ],
      );
      await tester.pumpAndSettle();
      expect(
        find.text('Bank transfer, account in United Arab Emirates'),
        findsOneWidget,
      );
      expect(find.textContaining('being reviewed'), findsOneWidget);
      expect(find.text('•••• 4567'), findsOneWidget);
      final update = find.text('Update bank details');
      await tester.ensureVisible(update);
      await tester.tap(update);
      await tester.pumpAndSettle();
      expect(find.byType(EurManualSetupScreen), findsOneWidget);
    },
  );

  for (final dinars in [true, false]) {
    testWidgets('choosing a manual country saves it and opens bank details, '
        'dinars ${dinars ? 'on' : 'off'}', (tester) async {
      final backend = FakeBackend();
      var saved = false;
      Map<String, dynamic> methods() {
        if (saved) {
          return manualMethods(
            eurState: 'not_configured',
            eurActions: const [],
          );
        }
        final base = payoutMethodsFixture(
          preference: null,
          eurState: 'not_configured',
          eurActions: const [],
          dzdActions: const [],
          country: null,
          countries: const ['FR'],
          hasProfile: false,
          dzdSupported: dinars,
          options: dinars
              ? const ['eur_only', 'dzd_only', 'both']
              : const ['eur_only'],
        );
        final eur = Map<String, dynamic>.from(base['eur'] as Map);
        eur['rail'] = 'stripe_connect';
        eur['manual_countries'] = const [
          'AE',
          'TR',
          'CN',
          'QA',
          'SA',
          'MA',
          'TN',
        ];
        base['eur'] = eur;
        return base;
      }

      backend
        ..handle('GET', _methodsPath, (_) => FakeResponse(200, methods()))
        ..handle('PATCH', _methodsPath, (request) {
          expect(request.body['preference'], 'eur_only');
          expect(request.body['country'], 'AE');
          saved = true;
          return FakeResponse(
            200,
            manualMethods(eurState: 'not_configured', eurActions: const []),
          );
        });
      await pumpApp(
        tester,
        const PayoutMethodsScreen(),
        routed: true,
        container: containerFor(backend),
        extraRoutes: [
          GoRoute(
            name: Routes.eurManualProfileSetup,
            path: '/eur-manual-fixture',
            builder: (_, _) => const EurManualSetupScreen(),
          ),
        ],
      );
      await tester.pumpAndSettle();
      if (dinars) {
        await showPayoutChoices(tester);
        await tester.tap(payoutChoice('Euros'));
      } else {
        await tester.tap(find.text('Set up my bank account'));
      }
      // The button keeps loading while the country is asked.
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('Where is your bank account?'), findsOneWidget);
      expect(find.text('France'), findsOneWidget);
      expect(find.text('United Arab Emirates'), findsOneWidget);
      await tester.tap(find.text('United Arab Emirates'));
      await tester.pumpAndSettle();
      expect(backend.to('PATCH', _methodsPath), hasLength(1));
      expect(find.byType(EurManualSetupScreen), findsOneWidget);
    });
  }

  for (final (country, name, onWeb) in [
    ('FR', 'France', true),
    ('MA', 'Morocco', false),
  ]) {
    testWidgets('setup asks the country first, also after another was saved: '
        '$name', (tester) async {
      final browser = _FakeBrowser();
      final previous = UrlLauncherPlatform.instance;
      UrlLauncherPlatform.instance = browser;
      addTearDown(() => UrlLauncherPlatform.instance = previous);
      // The other kind of country was picked by mistake; no account exists.
      var saved = onWeb ? 'AE' : 'FR';
      Map<String, dynamic> methods() {
        final manual = saved != 'FR';
        final data = manualMethods(
          country: saved,
          eurActions: [manual ? 'configure_eur_manual' : 'configure_eur'],
          options: const ['eur_only'],
          manual: manual,
        );
        (data['eur'] as Map)
          ..['manual_countries'] = const ['AE', 'MA']
          ..['country_supported'] = true;
        (data['dzd'] as Map)['supported'] = false;
        return data;
      }

      final backend = FakeBackend()
        ..handle('GET', _methodsPath, (_) => FakeResponse(200, methods()))
        ..handle('PATCH', _methodsPath, (request) {
          saved = request.body['country'] as String;
          return FakeResponse(200, methods());
        })
        ..on(
          'POST',
          '$_methodsPath/stripe/onboarding',
          const FakeResponse(201, {
            'onboarding_url': 'https://wassla.eu/fixture',
          }),
        );
      await pumpApp(
        tester,
        const PayoutMethodsScreen(),
        routed: true,
        container: containerFor(backend),
        extraRoutes: [
          GoRoute(
            name: Routes.eurManualProfileSetup,
            path: '/eur-manual-fixture',
            builder: (_, _) => const EurManualSetupScreen(),
          ),
        ],
      );
      await tester.pumpAndSettle();
      await tester.tap(
        find.text(onWeb ? 'Add my bank details' : 'Set up my bank account'),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('Where is your bank account?'), findsOneWidget);
      expect(browser.opened, isEmpty);
      expect(backend.to('PATCH', _methodsPath), isEmpty);
      await tester.tap(find.text(name));
      await tester.pumpAndSettle();
      expect(backend.to('PATCH', _methodsPath).single.body['country'], country);
      expect(browser.opened, [if (onWeb) 'https://wassla.eu/fixture']);
      expect(
        backend.to('POST', '$_methodsPath/stripe/onboarding'),
        hasLength(onWeb ? 1 : 0),
      );
      expect(
        find.byType(EurManualSetupScreen),
        onWeb ? findsNothing : findsOneWidget,
      );
    });
  }

  testWidgets('submits bank details and uploads the bank document', (
    tester,
  ) async {
    var submitted = false;
    final backend = FakeBackend()
      ..handle(
        'GET',
        _methodsPath,
        (_) => FakeResponse(
          200,
          manualMethods(
            eurActions: submitted
                ? const ['replace_eur_manual_profile']
                : const ['configure_eur_manual'],
            eurState: submitted ? 'pending_review' : 'setup_required',
            profile: submitted
                ? const {
                    'reference': 'p-1',
                    'review_state': 'pending_review',
                    'iban_last_four': '4567',
                    'bank_country': 'AE',
                  }
                : null,
          ),
        ),
      )
      ..handle('POST', _proofPath, (request) {
        expect(request.body.keys, contains('image__filename'));
        return const FakeResponse(201, {'reference': 'proof-fixture'});
      })
      ..handle('POST', _eurManualPath, (request) {
        expect(request.body, {
          'expected_revision': 2,
          'first_name': 'Fixture',
          'last_name': 'Traveler',
          'bank_country': 'AE',
          'iban': 'AE070331234567890123456',
          'bic': 'TESTAEAD',
          'bank_name': 'Fixture Bank',
          'proof_reference': 'proof-fixture',
          'consent_policy': 'payout_profile_v1',
        });
        submitted = true;
        return FakeResponse(201, {
          'mobile': manualMethods(
            eurState: 'pending_review',
            eurActions: const ['replace_eur_manual_profile'],
          )['eur'],
        });
      });
    await pumpApp(
      tester,
      const EurManualSetupScreen(),
      routed: true,
      container: containerFor(backend),
      extraRoutes: [
        GoRoute(
          name: Routes.eurManualProfileSetup,
          path: '/eur-manual-fixture',
          builder: (_, _) => const EurManualSetupScreen(),
        ),
      ],
    );
    await tester.pumpAndSettle();
    expect(
      find.text(
        'We check it before your first payout. Wassla pays the transfer; your '
        'bank may take a small fee. Applies to future payouts only.',
      ),
      findsOneWidget,
    );
    final fields = find.byType(TextFormField);
    for (final (index, value) in [
      (0, 'Fixture'),
      (1, 'Traveler'),
      (2, 'AE07 0331 2345 6789 0123 456'),
      (3, 'TESTAEAD'),
      (4, 'Fixture Bank'),
    ]) {
      await tester.ensureVisible(fields.at(index));
      await tester.enterText(fields.at(index), value);
    }
    await _pickDocument(tester);
    final submit = find.text('Send for checking');
    await tester.ensureVisible(submit);
    await tester.pumpAndSettle();
    await tester.tap(submit);
    for (var i = 0; i < 100 && !submitted; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 10)),
      );
      await tester.pump(const Duration(milliseconds: 16));
    }
    await tester.pumpAndSettle();
    expect(backend.to('POST', _eurManualPath), hasLength(1));
    expect(find.byType(EurManualSetupScreen), findsNothing);
  });

  testWidgets('a chosen PDF is shown as selected without its name or path', (
    tester,
  ) async {
    const privateName = 'private-statement-iban.pdf';
    final backend = FakeBackend()
      ..on(
        'GET',
        _methodsPath,
        FakeResponse(
          200,
          manualMethods(eurActions: const ['configure_eur_manual']),
        ),
      );
    await pumpApp(
      tester,
      const EurManualSetupScreen(),
      routed: true,
      container: _containerWithPdfPicker(
        backend,
        () async => XFile.fromData(_pdfBytes(), path: privateName),
      ),
      extraRoutes: [
        GoRoute(
          name: Routes.eurManualProfileSetup,
          path: '/eur-manual-fixture',
          builder: (_, _) => const EurManualSetupScreen(),
        ),
      ],
    );
    await tester.pumpAndSettle();
    await _choosePdf(tester);
    final l = L.of(tester.element(find.byType(EurManualSetupScreen)));
    expect(find.text(l.payoutEurManualPdfSelected), findsOneWidget);
    expect(find.text(l.payoutEurManualDocumentReplace), findsOneWidget);
    expect(find.textContaining(privateName), findsNothing);
    expect(find.textContaining('.pdf'), findsNothing);
    expect(backend.to('POST', _proofPath), isEmpty);
    expect(backend.to('POST', _eurManualPath), isEmpty);
  });

  testWidgets('cancelled, oversized or invalid PDF replacements keep the PDF', (
    tester,
  ) async {
    final backend = FakeBackend()
      ..on(
        'GET',
        _methodsPath,
        FakeResponse(
          200,
          manualMethods(eurActions: const ['configure_eur_manual']),
        ),
      );
    XFile? answer;
    await pumpApp(
      tester,
      const EurManualSetupScreen(),
      routed: true,
      container: _containerWithPdfPicker(backend, () async => answer),
      extraRoutes: [
        GoRoute(
          name: Routes.eurManualProfileSetup,
          path: '/eur-manual-fixture',
          builder: (_, _) => const EurManualSetupScreen(),
        ),
      ],
    );
    await tester.pumpAndSettle();
    final l = L.of(tester.element(find.byType(EurManualSetupScreen)));
    answer = XFile.fromData(_pdfBytes(), path: 'first.pdf');
    await _choosePdf(tester);
    expect(find.text(l.payoutEurManualPdfSelected), findsOneWidget);

    answer = null;
    await _choosePdf(tester, replace: true);
    expect(find.text(l.payoutEurManualPdfSelected), findsOneWidget);
    expect(find.text(l.payoutEurManualPdfInvalid), findsNothing);
    expect(find.text(l.payoutEurManualPdfTooLarge), findsNothing);

    answer = XFile.fromData(_oversizedPdfBytes(), path: 'oversized.pdf');
    await _choosePdf(tester, replace: true);
    expect(find.text(l.payoutEurManualPdfTooLarge), findsOneWidget);
    expect(find.text(l.payoutEurManualPdfSelected), findsOneWidget);

    answer = XFile.fromData(
      Uint8List.fromList('plain text, not a PDF document'.codeUnits),
      path: 'fake.pdf',
    );
    await _choosePdf(tester, replace: true);
    expect(find.text(l.payoutEurManualPdfInvalid), findsOneWidget);
    expect(find.text(l.payoutEurManualPdfTooLarge), findsNothing);
    expect(find.text(l.payoutEurManualPdfSelected), findsOneWidget);

    answer = XFile.fromData(_pdfBytes(), path: 'statement.png');
    await _choosePdf(tester, replace: true);
    expect(find.text(l.payoutEurManualPdfInvalid), findsOneWidget);
    expect(find.text(l.payoutEurManualPdfSelected), findsOneWidget);

    answer = XFile.fromData(_pdfBytes(), path: 'replacement.pdf');
    await _choosePdf(tester, replace: true);
    expect(find.text(l.payoutEurManualPdfInvalid), findsNothing);
    expect(find.text(l.payoutEurManualPdfTooLarge), findsNothing);
    expect(find.text(l.payoutEurManualPdfSelected), findsOneWidget);
    expect(backend.to('POST', _proofPath), isEmpty);
  });

  testWidgets('a short %PDF- file fails before upload and keeps the PDF', (
    tester,
  ) async {
    final backend = FakeBackend()
      ..on(
        'GET',
        _methodsPath,
        FakeResponse(
          200,
          manualMethods(eurActions: const ['configure_eur_manual']),
        ),
      );
    XFile? answer;
    await pumpApp(
      tester,
      const EurManualSetupScreen(),
      routed: true,
      container: _containerWithPdfPicker(backend, () async => answer),
      extraRoutes: [
        GoRoute(
          name: Routes.eurManualProfileSetup,
          path: '/eur-manual-fixture',
          builder: (_, _) => const EurManualSetupScreen(),
        ),
      ],
    );
    await tester.pumpAndSettle();
    final l = L.of(tester.element(find.byType(EurManualSetupScreen)));
    answer = XFile.fromData(_pdfBytes(), path: 'first.pdf');
    await _choosePdf(tester);
    expect(find.text(l.payoutEurManualPdfSelected), findsOneWidget);

    // Eight bytes: the `%PDF-` prefix alone is under the server's 16 bytes.
    answer = XFile.fromData(
      Uint8List.fromList('%PDF-1.4'.codeUnits),
      path: 'short.pdf',
    );
    await _choosePdf(tester, replace: true);
    expect(find.text(l.payoutEurManualPdfInvalid), findsOneWidget);
    expect(find.text(l.payoutEurManualPdfTooLarge), findsNothing);
    expect(find.text(l.payoutEurManualPdfSelected), findsOneWidget);
    expect(backend.to('POST', _proofPath), isEmpty);
  });

  testWidgets(
    'uploads a chosen PDF as bank_document.pdf then submits its reference',
    (tester) async {
      var submitted = false;
      final steps = <String>[];
      final backend = FakeBackend()
        ..handle(
          'GET',
          _methodsPath,
          (_) => FakeResponse(
            200,
            manualMethods(
              eurActions: submitted
                  ? const ['replace_eur_manual_profile']
                  : const ['configure_eur_manual'],
              eurState: submitted ? 'pending_review' : 'setup_required',
              profile: submitted
                  ? const {
                      'reference': 'p-1',
                      'review_state': 'pending_review',
                      'iban_last_four': '4567',
                      'bank_country': 'AE',
                    }
                  : null,
            ),
          ),
        )
        ..handle('POST', _proofPath, (request) {
          steps.add('proof');
          expect(request.body, {
            'image__filename': 'bank_document.pdf',
            'image__content_type': 'application/pdf',
          });
          return const FakeResponse(201, {'reference': 'pdf-proof-fixture'});
        })
        ..handle('POST', _eurManualPath, (request) {
          steps.add('submit');
          expect(request.body, {
            'expected_revision': 2,
            'first_name': 'Fixture',
            'last_name': 'Traveler',
            'bank_country': 'AE',
            'iban': 'AE070331234567890123456',
            'bic': 'TESTAEAD',
            'bank_name': 'Fixture Bank',
            'proof_reference': 'pdf-proof-fixture',
            'consent_policy': 'payout_profile_v1',
          });
          submitted = true;
          return FakeResponse(201, {
            'mobile': manualMethods(
              eurState: 'pending_review',
              eurActions: const ['replace_eur_manual_profile'],
            )['eur'],
          });
        });
      await pumpApp(
        tester,
        const EurManualSetupScreen(),
        routed: true,
        container: _containerWithPdfPicker(
          backend,
          () async =>
              XFile.fromData(_pdfBytes(), path: 'private-statement.pdf'),
        ),
        extraRoutes: [
          GoRoute(
            name: Routes.eurManualProfileSetup,
            path: '/eur-manual-fixture',
            builder: (_, _) => const EurManualSetupScreen(),
          ),
        ],
      );
      await tester.pumpAndSettle();
      await _fillBankDetails(tester);
      await _choosePdf(tester);
      expect(find.text('PDF selected'), findsOneWidget);
      expect(backend.to('POST', _proofPath), isEmpty);
      final submit = find.text('Send for checking');
      await tester.ensureVisible(submit);
      await tester.pumpAndSettle();
      await tester.tap(submit);
      for (var i = 0; i < 100 && !submitted; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 10)),
        );
        await tester.pump(const Duration(milliseconds: 16));
      }
      await tester.pumpAndSettle();
      expect(steps, ['proof', 'submit']);
      expect(backend.to('POST', _proofPath), hasLength(1));
      expect(backend.to('POST', _eurManualPath), hasLength(1));
      expect(find.byType(EurManualSetupScreen), findsNothing);
    },
  );

  testWidgets('rejects a bad checksum and a mismatched BIC before upload', (
    tester,
  ) async {
    final backend = FakeBackend()
      ..on(
        'GET',
        _methodsPath,
        FakeResponse(
          200,
          manualMethods(eurActions: const ['configure_eur_manual']),
        ),
      );
    await pumpApp(
      tester,
      const EurManualSetupScreen(),
      routed: true,
      container: containerFor(backend),
      extraRoutes: [
        GoRoute(
          name: Routes.eurManualProfileSetup,
          path: '/eur-manual-fixture',
          builder: (_, _) => const EurManualSetupScreen(),
        ),
      ],
    );
    await tester.pumpAndSettle();
    final fields = find.byType(TextFormField);
    for (final (index, value) in [
      (0, 'Fixture'),
      (1, 'Traveler'),
      (2, 'AE080331234567890123456'),
      (3, 'TESTTRAE'),
      (4, 'Fixture Bank'),
    ]) {
      await tester.ensureVisible(fields.at(index));
      await tester.enterText(fields.at(index), value);
    }
    await _pickDocument(tester);
    final submit = find.text('Send for checking');
    await tester.ensureVisible(submit);
    await tester.pumpAndSettle();
    await tester.tap(submit);
    await tester.pumpAndSettle();
    final l = L.of(tester.element(find.byType(EurManualSetupScreen)));
    expect(find.text(l.validationEurManualAccount), findsOneWidget);
    expect(find.text(l.validationEurManualBic), findsOneWidget);
    expect(backend.to('POST', _proofPath), isEmpty);
    expect(backend.to('POST', _eurManualPath), isEmpty);
  });

  testWidgets(
    'refused and oversized uploads show their own message without refreshing revision',
    (tester) async {
      for (final (code, expected) in [
        (
          'payout_document_refused',
          "We couldn't accept this document. Upload a clear photo or a plain PDF without a password.",
        ),
        (
          'payout_document_too_large',
          'That file is over 8 MB. Choose a smaller one.',
        ),
      ]) {
        var methodReads = 0;
        var uploads = 0;
        final backend = FakeBackend()
          ..handle('GET', _methodsPath, (_) {
            methodReads++;
            return FakeResponse(
              200,
              manualMethods(eurActions: const ['configure_eur_manual']),
            );
          })
          ..handle('POST', _proofPath, (_) {
            uploads++;
            return FakeResponse(400, {'code': code, 'detail': 'Refused.'});
          });
        await pumpApp(
          tester,
          const EurManualSetupScreen(),
          routed: true,
          container: _containerWithPdfPicker(
            backend,
            () async =>
                XFile.fromData(_pdfBytes(), path: 'private-statement.pdf'),
          ),
          extraRoutes: [
            GoRoute(
              name: Routes.eurManualProfileSetup,
              path: '/eur-manual-fixture',
              builder: (_, _) => const EurManualSetupScreen(),
            ),
          ],
        );
        await tester.pumpAndSettle();
        final readsAfterLoad = methodReads;
        await _fillBankDetails(tester);
        await _choosePdf(tester);
        final submit = find.text('Send for checking');
        await tester.ensureVisible(submit);
        await tester.pumpAndSettle();
        await tester.tap(submit);
        for (var i = 0; i < 100 && uploads == 0; i++) {
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 10)),
          );
          await tester.pump(const Duration(milliseconds: 16));
        }
        await tester.pumpAndSettle();
        expect(find.text(expected), findsOneWidget);
        expect(find.textContaining('changed while you were'), findsNothing);
        expect(methodReads, readsAfterLoad);
        expect(backend.to('POST', _eurManualPath), isEmpty);
      }
    },
  );

  testWidgets('manual EUR screen renders right-to-left in Arabic', (
    tester,
  ) async {
    final backend = FakeBackend()
      ..on(
        'GET',
        _methodsPath,
        FakeResponse(
          200,
          manualMethods(eurActions: const ['configure_eur_manual']),
        ),
      );
    await pumpApp(
      tester,
      const EurManualSetupScreen(),
      routed: true,
      locale: const Locale('ar'),
      device: const DeviceProfile(
        name: 'Arabic (360x760)',
        size: Size(360, 760),
      ),
      container: _containerWithPdfPicker(
        backend,
        () async => XFile.fromData(_pdfBytes(), path: 'private-statement.pdf'),
      ),
      extraRoutes: [
        GoRoute(
          name: Routes.eurManualProfileSetup,
          path: '/eur-manual-fixture',
          builder: (_, _) => const EurManualSetupScreen(),
        ),
      ],
    );
    await tester.pumpAndSettle();
    expect(
      Directionality.of(tester.element(find.byType(EurManualSetupScreen))),
      TextDirection.rtl,
    );
    final l = L.of(tester.element(find.byType(EurManualSetupScreen)));
    expect(find.text(l.payoutEurManualHint), findsOneWidget);
    await _choosePdf(tester);
    expect(find.text(l.payoutEurManualPdfSelected), findsOneWidget);
    expect(find.text(l.payoutEurManualDocumentReplace), findsOneWidget);
    expect(find.textContaining('private-statement'), findsNothing);
    expect(backend.to('POST', _proofPath), isEmpty);
  });

  testWidgets('offline failure keeps the setup screen recoverable', (
    tester,
  ) async {
    final backend = FakeBackend()
      ..on(
        'GET',
        _methodsPath,
        const FakeResponse(503, {'detail': 'unavailable'}),
      );
    await pumpApp(
      tester,
      const EurManualSetupScreen(),
      routed: true,
      container: containerFor(backend),
      extraRoutes: [
        GoRoute(
          name: Routes.eurManualProfileSetup,
          path: '/eur-manual-fixture',
          builder: (_, _) => const EurManualSetupScreen(),
        ),
      ],
    );
    await tester.pumpAndSettle();
    final l = L.of(tester.element(find.byType(EurManualSetupScreen)));
    expect(find.text(l.actionRetry), findsWidgets);
  });
}
