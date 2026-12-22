/// Fixed price (FP), sender side: the deadline-passed choice, editing dates
/// only, and the `parcel.deadline_passed` notification.
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shiptrip/core/format/locale_formats.dart';
import 'package:shiptrip/core/format/sentences.dart';
import 'package:shiptrip/core/live/live_updates.dart';
import 'package:shiptrip/core/money/money.dart';
import 'package:shiptrip/domain/notification.dart';
import 'package:shiptrip/features/notifications/notifications_screen.dart';
import 'package:shiptrip/features/requests/request_detail_screen.dart';
import 'package:shiptrip/l10n/app_localizations.dart';

import 'support/discovery_harness.dart';
import 'support/fake_api.dart';
import 'support/fp_screenshots.dart';
import 'support/harness.dart';

Map<String, dynamic> _place(int id, String name, String country) => {
  'id': id,
  'country_code': country,
  'place_type': 'locality',
  'name': name,
  'display_label': name,
  'parent_name': '',
  'matching_locality': {'id': id, 'name': name},
};

Map<String, dynamic> _request({
  required DateTime readyStart,
  required DateTime readyEnd,
  required DateTime deadline,
  String status = 'open',
}) => {
  'id': 42,
  'sender_id': 42,
  'status': status,
  'schema_version': 3,
  'title': 'Passport',
  'description': '',
  'category': 'documents',
  'fragile': false,
  'handling_notes': '',
  'declared_value_eur_cents': 0,
  'traveler_reward_eur_cents': 1650,
  'boost_eur_cents': 0,
  'total_offered_reward_eur_cents': 1650,
  'ready_window_start': readyStart.toUtc().toIso8601String(),
  'ready_window_end': readyEnd.toUtc().toIso8601String(),
  'deadline_at': deadline.toUtc().toIso8601String(),
  'media': <Object>[],
  'pickup_place': _place(11, 'Paris', 'FR'),
  'delivery_place': _place(22, 'Algiers', 'DZ'),
};

Map<String, dynamic> _price() => const {
  'currency': 'EUR',
  'traveler_reward_eur_cents': 1650,
  'economics': {
    'traveler_reward_minor': 1650,
    'commission_rate_bps': 2500,
    'platform_fee_minor': 413,
    'sender_total_minor': 2063,
  },
  'commission_rate_bps': 2500,
  'pricing_version': 'v1',
  'actual_weight_kg': '1.00',
  'volumetric_weight_kg': '0.50',
  'chargeable_weight_kg': '1.0',
};

Map<String, dynamic> _pricing({required DateTime autoRefundAt}) => {
  'delivery_request_id': 42,
  'request_status': 'open',
  'currency': 'EUR',
  'price': _price(),
  'boost': {'currency': 'EUR', 'boost_eur_cents': 0},
  'chosen_terms': {'terms_status': 'unavailable', 'currency': 'EUR'},
  'payment': {
    'reference': 'pay-42',
    'amount_eur_cents': 2063,
    'paid_eur_cents': 2063,
    'refundable_currency': 'EUR',
    'refundable_amount_minor': 2063,
    'outstanding_eur_cents': 0,
    'order_status': 'paid',
  },
  'deadline_passed': true,
  'auto_refund_at': autoRefundAt.toUtc().toIso8601String(),
  'actions': {
    'can_pay': false,
    'can_edit_boost': false,
    'can_extend_deadline': true,
    'can_cancel': true,
  },
};

FakeBackend _detailBackend({
  required DateTime readyStart,
  required DateTime readyEnd,
  required DateTime deadline,
  required DateTime autoRefundAt,
}) => FakeBackend()
  ..on('GET', '/api/me', FakeResponse(200, meFixture()))
  ..on(
    'GET',
    '/api/parcels/42',
    FakeResponse(
      200,
      _request(readyStart: readyStart, readyEnd: readyEnd, deadline: deadline),
    ),
  )
  ..on(
    'GET',
    '/api/parcels/42/pricing',
    FakeResponse(200, _pricing(autoRefundAt: autoRefundAt)),
  )
  ..on('GET', '/api/matches', FakeResponse(200, <Object>[]))
  ..on(
    'POST',
    '/api/parcels/42/cancel',
    FakeResponse(
      200,
      _request(
        readyStart: readyStart,
        readyEnd: readyEnd,
        deadline: deadline,
        status: 'cancelled',
      ),
    ),
  )
  ..on(
    'PATCH',
    '/api/parcels/42',
    FakeResponse(
      200,
      _request(readyStart: readyStart, readyEnd: readyEnd, deadline: deadline),
    ),
  );

void main() {
  loadFpScreenshotFonts();

  group('parcel.deadline_passed', () {
    for (final raw in const ['parcel.deadline_passed']) {
      test('$raw parses, opens the request and refreshes it', () {
        final notification = AppNotification.fromJson({
          'id': 1,
          'channel': raw,
          'payload': {
            'parcel_id': 42,
            'auto_refund_at': '2026-12-24T09:00:00Z',
          },
        });
        expect(notification.channel, NotificationChannel.parcelDeadlinePassed);
        expect((notification.destination! as OpenRequest).requestId, 42);
        final resources = resourcesForLiveEvent(raw, {'parcel_id': 42});
        expect(resources, contains(const LiveResource.request(42)));
        expect(resources, contains(const LiveResource.deposit(42)));
        expect(resources, contains(const LiveResource.notifications()));
      });
    }

    test('request_id in the payload also opens the request', () {
      final notification = AppNotification.fromJson(const {
        'id': 2,
        'channel': 'parcel.deadline_passed',
        'payload': {'request_id': 9},
      });
      expect((notification.destination! as OpenRequest).requestId, 9);
    });

    test('the copy exists in English, French and Arabic without "deposit"', () {
      for (final locale in const [Locale('en'), Locale('fr'), Locale('ar')]) {
        final copy = lookupL(locale).notificationParcelDeadlinePassed;
        expect(copy.trim(), isNotEmpty);
        final lower = copy.toLowerCase();
        for (final banned in ['deposit', 'acompte', 'dépôt', 'عربون']) {
          expect(lower, isNot(contains(banned)), reason: '$locale: $copy');
        }
      }
      final en = lookupL(const Locale('en')).notificationParcelDeadlinePassed;
      expect(en, contains('No traveler by your deadline'));
      expect(en, contains('full refund'));
    });

    testWidgets('the inbox row shows the deadline-passed copy', (tester) async {
      final backend = discoveryBackend()
        ..on(
          'GET',
          '/api/notifications',
          const FakeResponse(200, {
            'count': 1,
            'next': null,
            'results': [
              {
                'id': 1,
                'channel': 'parcel.deadline_passed',
                'payload': {
                  'parcel_id': 42,
                  'auto_refund_at': '2026-12-24T09:00:00Z',
                },
                'read_at': null,
                'created_at': '2026-12-17T09:00:00Z',
              },
            ],
          }),
        )
        ..on('POST', '/api/notifications/1/read', const FakeResponse(204, {}));
      await pumpApp(
        tester,
        const NotificationsScreen(),
        container: discoveryContainer(backend),
        routed: true,
      );
      await tester.pumpAndSettle();
      final l = lookupL(const Locale('en'));
      expect(find.text(l.notificationParcelDeadlinePassed), findsOneWidget);
    });
  });

  group('deadline passed card', () {
    late DateTime readyStart;
    late DateTime readyEnd;
    late DateTime deadline;
    late DateTime autoRefundAt;

    setUp(() {
      final now = DateTime.now();
      readyStart = DateTime(now.year, now.month, now.day + 10, 9);
      readyEnd = DateTime(now.year, now.month, now.day + 10, 12);
      deadline = DateTime(now.year, now.month, now.day + 20, 9);
      autoRefundAt = DateTime(now.year, now.month, now.day + 27, 9);
    });

    FakeBackend backend() => _detailBackend(
      readyStart: readyStart,
      readyEnd: readyEnd,
      deadline: deadline,
      autoRefundAt: autoRefundAt,
    );

    for (final locale in const [Locale('en'), Locale('fr'), Locale('ar')]) {
      testWidgets('renders at the top in ${locale.languageCode}', (
        tester,
      ) async {
        final boundary = GlobalKey();
        await pumpApp(
          tester,
          const RequestDetailScreen(requestId: 42),
          container: containerFor(backend()),
          locale: locale,
          device: const DeviceProfile(name: '360x740', size: Size(360, 740)),
          routed: true,
          captureBoundary: boundary,
        );
        await tester.pumpAndSettle();
        final l = lookupL(locale);
        final title = find.text(l.requestDeadlinePassedTitle);
        expect(title, findsOneWidget);
        final autoRefund = datedSentence(
          l.requestDeadlineAutoRefund(
            LocaleFormats.dayMonth(locale, autoRefundAt.toLocal()),
          ),
        );
        await tester.scrollUntilVisible(find.text(autoRefund), 120);
        expect(find.text(autoRefund), findsOneWidget);
        expect(find.text(l.requestExtendDeadlineAction), findsOneWidget);
        expect(
          find.text(
            l.requestGetAmountBack(Money.eurCents(2063).format(locale)),
          ),
          findsOneWidget,
        );
        expect(find.text(l.requestFindTravelers), findsNothing);
        expect(find.text(l.boostAddAction), findsNothing);
        expect(tester.getTopLeft(title).dy, lessThan(740));
        expect(tester.takeException(), isNull);
        if (locale.languageCode != 'fr') {
          await saveFpScreenshot(
            tester,
            boundary,
            'deadline-passed-${locale.languageCode}',
          );
        }
      });
    }

    for (final language in const ['en', 'ar']) {
      testWidgets('the dates sheet fits 360 px in $language', (tester) async {
        final boundary = GlobalKey();
        await pumpApp(
          tester,
          const RequestDetailScreen(requestId: 42),
          container: containerFor(backend()),
          locale: Locale(language),
          device: const DeviceProfile(name: '360x740', size: Size(360, 740)),
          routed: true,
          captureBoundary: boundary,
        );
        await tester.pumpAndSettle();
        final l = lookupL(Locale(language));
        await tester.tap(find.text(l.requestExtendDeadlineAction));
        await tester.pumpAndSettle();
        expect(find.text(l.updateParcelDates), findsOneWidget);
        expect(tester.takeException(), isNull);
        await saveFpScreenshot(tester, boundary, 'dates-sheet-$language');
      });
    }

    testWidgets('Get a full refund confirms the whole amount and cancels', (
      tester,
    ) async {
      final server = backend();
      await pumpApp(
        tester,
        const RequestDetailScreen(requestId: 42),
        container: containerFor(server),
        routed: true,
      );
      await tester.pumpAndSettle();
      final l = lookupL(const Locale('en'));

      await tester.tap(find.text(l.requestGetAmountBack('€20.63')));
      await tester.pumpAndSettle();
      expect(find.text(l.requestRefundConfirmTitle), findsOneWidget);
      expect(
        find.text(
          l.requestRefundConfirmBody(
            Money.eurCents(2063).format(const Locale('en')),
          ),
        ),
        findsOneWidget,
      );
      await tester.tap(
        find.widgetWithText(TextButton, l.requestFullRefundAction),
      );
      await tester.pumpAndSettle();
      expect(server.to('POST', '/api/parcels/42/cancel'), hasLength(1));
    });

    testWidgets(
      'the Boost refund uses net captured dinars after a partial refund',
      (tester) async {
        final server = backend();
        final pricing = _pricing(autoRefundAt: autoRefundAt);
        pricing['boost'] = {
          'boost_eur_cents': 500,
          'boost_platform_fee_eur_cents': 125,
        };
        pricing['payment'] = {
          'paid_eur_cents': 2688,
          'amount_eur_cents': 2688,
          'refundable_currency': 'DZD',
          'refundable_amount_minor': 3120,
        };
        server.on('GET', '/api/parcels/42/pricing', FakeResponse(200, pricing));
        await pumpApp(
          tester,
          const RequestDetailScreen(requestId: 42),
          container: containerFor(server),
          routed: true,
        );
        await tester.pumpAndSettle();
        final l = lookupL(const Locale('en'));
        expect(find.text(l.boostKeptOrRefunded), findsOneWidget);
        final refund = find.text(
          l.requestGetAmountBack(
            Money.minor(3120, 'DZD', 0).format(const Locale('en')),
          ),
        );
        await tester.ensureVisible(refund);
        await tester.tap(refund);
        await tester.pumpAndSettle();
        expect(
          find.text(
            l.requestRefundConfirmBody(
              Money.minor(3120, 'DZD', 0).format(const Locale('en')),
            ),
          ),
          findsOneWidget,
        );
        expect(find.textContaining('€26.88'), findsNothing);
      },
    );

    testWidgets('Extend the deadline patches only dates', (tester) async {
      final server = backend();
      await pumpApp(
        tester,
        const RequestDetailScreen(requestId: 42),
        container: containerFor(server),
        routed: true,
      );
      await tester.pumpAndSettle();
      final l = lookupL(const Locale('en'));

      await tester.tap(find.text(l.requestExtendDeadlineAction));
      await tester.pumpAndSettle();
      expect(find.text(l.updateParcelDates), findsOneWidget);
      await tester.tap(find.text(l.requestDeadlineNextDay));
      await tester.pumpAndSettle();
      await tester.tap(find.text(l.updateParcelConfirm));
      await tester.pumpAndSettle();

      final patch = server.lastTo('PATCH', '/api/parcels/42');
      expect(patch, isNotNull);
      expect(patch!.body.keys.toSet(), {'deadline_at'});
      expect(patch.body.containsKey('pickup_place_id'), isFalse);
      expect(patch.body.containsKey('delivery_place_id'), isFalse);
    });
  });
}
