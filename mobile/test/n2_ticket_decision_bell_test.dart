/// N2: the bell displays the server-written ticket decision text.
///
/// The server writes `title`, `about` and `next_step` for
/// `leg_proof.status_changed` in the reader's language. The bell shows those
/// strings without reading reasons or document ids from the payload, and a tap
/// still opens the journey from the structured payload.
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shiptrip/domain/notification.dart';
import 'package:shiptrip/features/notifications/notifications_screen.dart';

import 'support/discovery_harness.dart';
import 'support/fake_api.dart';
import 'support/harness.dart';

Map<String, dynamic> _row(
  int id,
  Map<String, dynamic> payload, {
  String title = 'Your ticket was checked',
  String about = 'Paris → Algiers',
  String nextStep = 'See the decision and what to do next.',
}) => {
  'id': id,
  'channel': 'leg_proof.status_changed',
  'title': title,
  'about': about,
  'next_step': nextStep,
  'payload': payload,
  'read_at': null,
  'created_at': '2026-11-26T09:00:00Z',
};

Map<String, dynamic> _payload(String mode, String status, [String? outcome]) =>
    {
      'proof_id': 9,
      'journey_id': 11,
      'mode': mode,
      'status': status,
      'outcome': ?outcome,
    };

FakeBackend _inbox(List<Map<String, dynamic>> rows) => discoveryBackend()
  ..on(
    'GET',
    '/api/notifications',
    FakeResponse(200, {'count': rows.length, 'next': null, 'results': rows}),
  )
  ..handle(
    'POST',
    '/api/notifications/1/read',
    (_) => const FakeResponse(204, {}),
  );

void main() {
  group('the bell row', () {
    final english = <(Map<String, dynamic>, String)>[
      (
        _payload('FLIGHT', 'approved', 'approved'),
        'Your flight ticket is approved',
      ),
      (
        _payload('FLIGHT', 'rejected', 'rejected'),
        'Your flight ticket was not accepted',
      ),
      (
        _payload('FLIGHT', 'rejected', 'resubmission_requested'),
        'We need a new flight ticket',
      ),
      (
        _payload('SEA', 'approved', 'approved'),
        'Your ferry ticket is approved',
      ),
      (
        _payload('SEA', 'rejected', 'rejected'),
        'Your ferry ticket was not accepted',
      ),
      (
        _payload('SEA', 'rejected', 'resubmission_requested'),
        'We need a new ferry ticket',
      ),
    ];

    for (final (payload, title) in english) {
      testWidgets('shows the server title "$title"', (tester) async {
        await pumpDiscovery(
          tester,
          const NotificationsScreen(),
          _inbox([_row(1, payload, title: title)]),
          device: DeviceProfile.smallAndroid,
        );

        expect(find.text(title), findsOneWidget);
        expect(find.text('Paris → Algiers'), findsOneWidget);
        expect(
          find.text('See the decision and what to do next.'),
          findsOneWidget,
        );
      });
    }

    testWidgets('shows no reason, evidence or document identifier', (
      tester,
    ) async {
      await pumpDiscovery(
        tester,
        const NotificationsScreen(),
        _inbox([
          _row(1, {
            ..._payload('FLIGHT', 'rejected', 'rejected'),
            'reason': 'Passport number P1234567 is visible',
            'document_id': 'doc-77',
          }, title: 'Your flight ticket was not accepted'),
        ]),
      );

      expect(find.textContaining('P1234567'), findsNothing);
      expect(find.textContaining('doc-77'), findsNothing);
      expect(find.textContaining('rejected'), findsNothing);
    });

    test('an identity decision opens the trip it touched, or the ID page', () {
      AppNotification parsed(Map<String, dynamic> payload) =>
          AppNotification.fromJson({
            ..._row(1, payload, title: 'Your trip to Algiers is live'),
            'channel': 'kyc.status_changed',
          });
      final onTrip = parsed({'status': 'approved', 'journey_id': 11});
      expect((onTrip.destination! as OpenJourney).journeyId, 11);
      expect(parsed({'status': 'approved'}).destination, isA<OpenKyc>());
    });

    testWidgets('parses server wording and opens the journey on tap', (
      tester,
    ) async {
      final json = _row(
        1,
        _payload('FLIGHT', 'approved', 'approved'),
        title: 'Your flight ticket is approved',
        about: 'Paris → Algiers',
        nextStep: 'Your trip is verified for this flight.',
      );
      final parsed = AppNotification.fromJson(json);
      expect(parsed.title, 'Your flight ticket is approved');
      expect(parsed.about, 'Paris → Algiers');
      expect(parsed.nextStep, 'Your trip is verified for this flight.');
      expect((parsed.destination! as OpenJourney).journeyId, 11);

      await pumpDiscovery(tester, const NotificationsScreen(), _inbox([json]));

      await tester.tap(find.text('Your flight ticket is approved'));
      await tester.pumpAndSettle();

      expect(find.textContaining('at journey-detail'), findsOneWidget);
    });

    for (final (locale, title, about, nextStep) in [
      (
        'fr',
        'Votre billet d’avion est approuvé',
        'Paris → Alger',
        'Votre trajet est vérifié pour ce vol.',
      ),
      (
        'ar',
        'تمت الموافقة على تذكرة الطيران',
        'من باريس إلى الجزائر',
        'تم توثيق رحلتك لهذه الطائرة.',
      ),
    ]) {
      testWidgets('displays $locale server copy', (tester) async {
        await pumpDiscovery(
          tester,
          const NotificationsScreen(),
          _inbox([
            _row(
              1,
              _payload('FLIGHT', 'approved', 'approved'),
              title: title,
              about: about,
              nextStep: nextStep,
            ),
          ]),
          locale: Locale(locale),
          device: DeviceProfile.smallAndroid,
        );

        expect(find.text(title), findsOneWidget);
        expect(find.text(about), findsOneWidget);
        expect(find.text(nextStep), findsOneWidget);
        if (locale == 'ar') {
          expect(
            Directionality.of(tester.element(find.text(title))),
            TextDirection.rtl,
          );
        }
        expect(tester.takeException(), isNull);
      });
    }
  });
}
