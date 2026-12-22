/// A parcel's product lines, where a traveler opens it: the preview before a
/// proposal, the proposal, and the delivery.
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shiptrip/design/components/feedback.dart';
import 'package:shiptrip/design/components/primitives.dart';
import 'package:shiptrip/features/deals/deal_details_screen.dart';
import 'package:shiptrip/features/discovery/browse_screens.dart';
import 'package:shiptrip/features/offers/negotiation_screen.dart';
import 'package:shiptrip/l10n/app_localizations.dart';

import 'support/discovery_harness.dart';
import 'support/fake_api.dart';
import 'support/harness.dart';

const _phone = DeviceProfile(name: 'phone (360x740)', size: Size(360, 740));
const _detailPath = '/api/parcels/31';

/// Line breaks, then one word far wider than the screen, up to the limit.
final _longDescription = () {
  final start = 'First line\n\nSecond line ${'x' * 300}\n';
  return '$start${'word ' * ((1999 - start.length) ~/ 5)}end';
}();

Map<String, dynamic> _line({String description = 'Blue shirt, size M'}) => {
  'category': 'custom_clothing',
  'category_labels': {'en': 'Clothing', 'fr': 'Habillement', 'ar': 'الملابس'},
  'subcategory': 'custom_clothes',
  'subcategory_labels': {'en': 'Clothes', 'fr': 'Vêtements', 'ar': 'ملابس'},
  'description': description,
  'quantity': 2,
  'total_weight_kg': '1.50',
};

const _envelope = <String, dynamic>{
  'category': 'custom_documents',
  'category_labels': {'en': 'Envelope', 'fr': 'Enveloppe', 'ar': 'ظرف'},
  'subcategory': null,
  'subcategory_labels': null,
  'description': '',
  'quantity': 1,
  'total_weight_kg': null,
};

// ------------------------------------------------------------- the preview

FakeResponse _detail(List<Map<String, dynamic>> products) => FakeResponse(200, {
  'id': 31,
  'sender_id': 7,
  'status': 'open',
  'products': products,
});

FakeBackend _browse(FakeHandler detail) => discoveryBackend()
  ..on(
    'GET',
    '/api/discovery/requests',
    discoveryPage([requestCardFixture(31, title: 'Passport photos')]),
  )
  ..on('GET', '/api/journeys', FakeResponse(200, [liveJourneyFixture(3)]))
  ..handle('GET', _detailPath, detail);

Future<void> _openPreview(
  WidgetTester tester,
  FakeBackend backend, {
  Locale locale = const Locale('en'),
  bool settle = true,
}) async {
  await pumpDiscovery(
    tester,
    const BrowseRequestsScreen(focusRequestId: 31),
    backend,
    locale: locale,
    device: _phone,
    settle: settle,
  );
  // A skeleton never settles.
  if (!settle) {
    for (var i = 0; i < 20; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }
}

// ------------------------------------------------------------ the proposal

Future<FakeBackend> _openProposal(
  WidgetTester tester,
  List<Map<String, dynamic>> products, {
  Locale locale = const Locale('en'),
}) async {
  final match = {
    'id': 77,
    'parcel_id': 31,
    'sender_id': 7,
    'traveler_id': 42,
    'sender_name': 'Amina',
    'traveler_name': 'Karim',
    'status': 'pending',
    'parcel': {'id': 31, 'kind': 'delivery', 'products': products},
  };
  final backend = discoveryBackend()
    ..on('GET', '/api/matches/77', FakeResponse(200, match))
    ..on('GET', '/api/matches', FakeResponse(200, [match]))
    ..on('GET', '/api/matches/77/offers', const FakeResponse(200, <Object>[]));
  await pumpDiscovery(
    tester,
    const NegotiationScreen(matchId: 77),
    backend,
    locale: locale,
    device: _phone,
  );
  // Nothing to decide on this match, so its contents are behind Details.
  final details = find.text(lookupL(locale).requestDetails);
  await tester.ensureVisible(details);
  await tester.pumpAndSettle();
  await tester.tap(details);
  await tester.pumpAndSettle();
  return backend;
}

// ------------------------------------------------------------ the delivery

Future<void> _openDelivery(
  WidgetTester tester,
  List<Map<String, dynamic>> products, {
  required bool sender,
  Locale locale = const Locale('en'),
}) async {
  // meFixture is 42.
  final backend = discoveryBackend()
    ..on(
      'GET',
      '/api/deals/7',
      FakeResponse(200, {
        'id': 7,
        'sender_id': sender ? 42 : 99,
        'traveler_id': sender ? 99 : 42,
        'status': 'funded',
        'parcel': {
          'title': 'Winter clothes',
          'category': 'clothing',
          'weight_kg': '1.5',
          'products': products,
        },
      }),
    )
    ..on('GET', '/api/deals/7/problems', const FakeResponse(404))
    ..on('GET', '/api/deals/7/schedule-change', const FakeResponse(404));
  await pumpDiscovery(
    tester,
    const DealDetailsScreen(dealId: 7),
    backend,
    locale: locale,
    device: _phone,
  );
  final section = find.text(lookupL(locale).dealParcelDetails);
  await tester.scrollUntilVisible(
    section,
    200,
    scrollable: find.byType(Scrollable).first,
  );
  await tester.ensureVisible(section);
  await tester.pumpAndSettle();
  await tester.tap(section);
  await tester.pumpAndSettle();
}

void main() {
  final en = lookupL(const Locale('en'));

  group('the request preview, signed in', () {
    testWidgets('shows each line with its description and no value', (
      tester,
    ) async {
      final backend = _browse((_) => _detail([_line()]));
      await _openPreview(tester, backend);

      expect(find.text(en.parcelProducts), findsOneWidget);
      expect(find.text('Clothing · Clothes'), findsOneWidget);
      expect(find.text('Blue shirt, size M'), findsOneWidget);
      expect(find.text(en.parcelQuantity), findsOneWidget);
      expect(find.text(en.parcelLineWeight), findsOneWidget);
      expect(find.text(en.parcelLineValue), findsNothing);
      expect(backend.to('GET', _detailPath), hasLength(1));
    });

    testWidgets('holds a placeholder while the details load', (tester) async {
      final answer = Completer<FakeResponse>();
      await _openPreview(tester, _browse((_) => answer.future), settle: false);
      expect(find.byType(SkeletonLines), findsOneWidget);
      expect(find.text(en.parcelProducts), findsNothing);

      answer.complete(_detail([_line()]));
      await tester.pumpAndSettle();
      expect(find.byType(SkeletonLines), findsNothing);
      expect(find.text('Blue shirt, size M'), findsOneWidget);
    });

    testWidgets('a failed read offers a retry and keeps the carry action', (
      tester,
    ) async {
      var reads = 0;
      await _openPreview(
        tester,
        _browse(
          (_) => ++reads == 1 ? const FakeResponse(500) : _detail([_line()]),
        ),
      );
      expect(find.byType(InlineFailure), findsOneWidget);
      final carry = tester.widget<AppButton>(
        find.widgetWithText(AppButton, en.requestCarryAction),
      );
      expect(carry.onPressed, isNotNull);

      await tester.ensureVisible(find.text(en.actionRetry));
      await tester.pumpAndSettle();
      await tester.tap(find.text(en.actionRetry));
      await tester.pumpAndSettle();
      expect(find.byType(InlineFailure), findsNothing);
      expect(find.text('Blue shirt, size M'), findsOneWidget);
    });

    testWidgets('a parcel without product lines adds nothing', (tester) async {
      await _openPreview(tester, _browse((_) => _detail([])));
      expect(find.text(en.parcelProducts), findsNothing);
      expect(find.byType(SkeletonLines), findsNothing);
      expect(find.byType(InlineFailure), findsNothing);
    });
  });

  group('the proposal', () {
    for (final (code, label) in const [
      ('en', 'Clothing · Clothes'),
      ('fr', 'Habillement · Vêtements'),
      ('ar', 'الملابس · ملابس'),
    ]) {
      testWidgets('stored labels and the description ($code)', (tester) async {
        final backend = await _openProposal(tester, [
          _line(),
        ], locale: Locale(code));
        final l = lookupL(Locale(code));

        expect(find.text(l.parcelProducts), findsOneWidget);
        expect(find.text(label), findsOneWidget);
        expect(find.text('Blue shirt, size M'), findsOneWidget);
        expect(find.textContaining('custom_'), findsNothing);
        expect(find.text(l.parcelLineValue), findsNothing);
        expect(backend.to('GET', '/api/parcels/categories'), isEmpty);
      });
    }

    testWidgets('an envelope line is its name alone', (tester) async {
      await _openProposal(tester, [_envelope]);
      expect(find.text('Envelope'), findsOneWidget);
      expect(find.text(en.parcelQuantity), findsNothing);
      expect(find.text(en.parcelLineWeight), findsNothing);
      expect(find.text(en.parcelLineValue), findsNothing);
    });
  });

  group('the delivery', () {
    for (final sender in [false, true]) {
      testWidgets('shows the lines to the ${sender ? 'sender' : 'traveler'}', (
        tester,
      ) async {
        await _openDelivery(tester, [_line()], sender: sender);
        expect(find.text(en.parcelProducts), findsOneWidget);
        expect(find.text('Clothing · Clothes'), findsOneWidget);
        expect(find.text('Blue shirt, size M'), findsOneWidget);
        expect(find.text(en.parcelLineValue), findsNothing);
        expect(find.text(en.requestCategory), findsNothing);
        expect(find.text(en.requestCategoryOther), findsNothing);
      });
    }

    testWidgets(
      'hides the fallback category when products use a new category',
      (tester) async {
        final backend = discoveryBackend()
          ..on(
            'GET',
            '/api/deals/7',
            FakeResponse(200, {
              'id': 7,
              'sender_id': 42,
              'traveler_id': 99,
              'status': 'funded',
              'parcel': {
                'title': 'Snacks',
                'category': 'food',
                'weight_kg': '1.0',
                'products': const [
                  {
                    'category': 'food',
                    'category_labels': {
                      'en': 'Food',
                      'fr': 'Nourriture',
                      'ar': 'طعام',
                    },
                    'description': '',
                    'quantity': 1,
                    'total_weight_kg': '1.00',
                  },
                ],
              },
            }),
          )
          ..on('GET', '/api/deals/7/problems', const FakeResponse(404))
          ..on('GET', '/api/deals/7/schedule-change', const FakeResponse(404));
        await pumpDiscovery(
          tester,
          const DealDetailsScreen(dealId: 7),
          backend,
          device: _phone,
        );
        final section = find.text(en.dealParcelDetails);
        await tester.scrollUntilVisible(
          section,
          200,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.ensureVisible(section);
        await tester.pumpAndSettle();
        await tester.tap(section);
        await tester.pumpAndSettle();
        expect(find.text('Food'), findsOneWidget);
        expect(find.text(en.requestCategory), findsNothing);
        expect(find.text(en.requestCategoryOther), findsNothing);
      },
    );
  });

  group('the longest description at 360 px', () {
    void expectWrapped(WidgetTester tester) {
      expect(tester.takeException(), isNull);
      final box = tester.getRect(find.text(_longDescription));
      expect(box.left, greaterThanOrEqualTo(0));
      expect(box.right, lessThanOrEqualTo(_phone.size.width));
      expect(box.height, greaterThan(_phone.size.height / 2));
    }

    for (final code in const ['en', 'ar']) {
      testWidgets('preview, above the footer button ($code)', (tester) async {
        await _openPreview(
          tester,
          _browse((_) => _detail([_line(description: _longDescription)])),
          locale: Locale(code),
        );
        expectWrapped(tester);

        final sheet = tester.state<ScrollableState>(
          find
              .ancestor(
                of: find.text(_longDescription),
                matching: find.byType(Scrollable),
              )
              .first,
        );
        sheet.position.jumpTo(sheet.position.maxScrollExtent);
        await tester.pumpAndSettle();
        final footer = find.widgetWithText(
          AppButton,
          lookupL(Locale(code)).requestCarryAction,
        );
        expect(
          tester.getBottomLeft(find.text(_longDescription)).dy,
          lessThanOrEqualTo(tester.getTopLeft(footer).dy),
        );
      });

      testWidgets('proposal ($code)', (tester) async {
        await _openProposal(tester, [
          _line(description: _longDescription),
        ], locale: Locale(code));
        expectWrapped(tester);
      });

      testWidgets('delivery ($code)', (tester) async {
        await _openDelivery(
          tester,
          [_line(description: _longDescription)],
          sender: false,
          locale: Locale(code),
        );
        expectWrapped(tester);
      });
    }
  });
}
