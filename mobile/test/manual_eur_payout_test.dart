/// Manual EUR payout setup: country choice, status card, form and validation.
library;

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:shiptrip/app/router.dart';
import 'package:shiptrip/features/profile/eur_manual_setup_screen.dart';
import 'package:shiptrip/features/profile/payout_methods_screen.dart';
import 'package:shiptrip/l10n/app_localizations.dart';

import 'support/fake_api.dart';
import 'support/harness.dart';
import 'phase8fh6b_payout_screens_test.dart' show payoutMethodsFixture;

const _methodsPath = '/api/payouts/methods';
const _proofPath = '/api/payouts/proofs';
const _eurManualPath = '/api/payouts/profiles/eur-manual';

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
  final picker = find.text('Upload document');
  await tester.ensureVisible(picker);
  await tester.pumpAndSettle();
  await tester.tap(picker);
  await tester.pumpAndSettle();
  await tester.tap(find.text('From gallery'));
  await tester.pumpAndSettle();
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
      expect(find.text('EUR payouts by bank transfer'), findsOneWidget);
      expect(find.textContaining('being reviewed'), findsOneWidget);
      expect(find.text('•••• 4567'), findsOneWidget);
      expect(find.text('United Arab Emirates'), findsOneWidget);
      final update = find.text('Update bank details');
      await tester.ensureVisible(update);
      await tester.tap(update);
      await tester.pumpAndSettle();
      expect(find.byType(EurManualSetupScreen), findsOneWidget);
    },
  );

  testWidgets('choosing a manual country saves it and opens bank details', (
    tester,
  ) async {
    final backend = FakeBackend();
    var saved = false;
    Map<String, dynamic> methods() {
      if (saved) {
        return manualMethods(eurState: 'not_configured', eurActions: const []);
      }
      final base = payoutMethodsFixture(
        preference: null,
        eurState: 'not_configured',
        eurActions: const [],
        dzdActions: const [],
        country: null,
        countries: const ['FR'],
        hasProfile: false,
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
    await tester.tap(find.text('EUR only'));
    await tester.pumpAndSettle();
    expect(find.text('Payout account country'), findsOneWidget);
    expect(find.text('France'), findsOneWidget);
    expect(find.text('United Arab Emirates'), findsOneWidget);
    await tester.tap(find.text('United Arab Emirates'));
    await tester.pumpAndSettle();
    expect(backend.to('PATCH', _methodsPath), hasLength(1));
    expect(find.byType(EurManualSetupScreen), findsOneWidget);
  });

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
        'Wassla sends your earnings in euros by bank transfer and pays the '
        'sending fee. Your bank may charge a small fee to receive it.',
      ),
      findsOneWidget,
    );
    expect(
      find.text('Staff check these details before your first payout.'),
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
    final submit = find.text('Submit bank details');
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
    final submit = find.text('Submit bank details');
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
      Directionality.of(tester.element(find.byType(EurManualSetupScreen))),
      TextDirection.rtl,
    );
    final l = L.of(tester.element(find.byType(EurManualSetupScreen)));
    expect(find.text(l.payoutEurManualFeeNotice), findsOneWidget);
    expect(find.text(l.payoutEurManualReviewNotice), findsOneWidget);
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
