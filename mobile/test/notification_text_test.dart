/// Tests for server-written notification text (`title`, `about`, `next_step`).
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shiptrip/app/router.dart';
import 'package:shiptrip/design/components/primitives.dart';
import 'package:shiptrip/features/notifications/notifications_screen.dart';
import 'package:shiptrip/l10n/app_localizations.dart';

import 'support/discovery_harness.dart';
import 'support/fake_api.dart';
import 'support/harness.dart';

Map<String, dynamic> _row({
  required int id,
  required String channel,
  required String title,
  String about = '',
  String nextStep = '',
  Map<String, dynamic> payload = const {},
  String? readAt,
  String createdAt = '2026-12-24T09:00:00Z',
}) => {
  'id': id,
  'channel': channel,
  'title': title,
  'about': about,
  'next_step': nextStep,
  'payload': payload,
  'read_at': readAt,
  'created_at': createdAt,
};

Map<String, dynamic> _offerMatch({
  int id = 77,
  String parcelTitle = 'Documents',
  String from = 'Paris',
  String to = 'Algiers',
}) => {
  'id': id,
  'parcel_id': 31,
  'journey_id': 11,
  'sender_id': 99,
  'traveler_id': 42,
  'sender_name': 'Sarah',
  'traveler_name': 'Amina',
  'status': 'pending',
  'deal_id': null,
  'parcel': {
    'id': 31,
    'kind': 'delivery',
    'title': parcelTitle,
    'category': 'documents',
    'origin': {
      'id': 1,
      'name': from,
      'display_label': from,
      'place_type': 'locality',
      'country_code': 'FR',
    },
    'destination': {
      'id': 2,
      'name': to,
      'display_label': to,
      'place_type': 'locality',
      'country_code': 'DZ',
    },
  },
  'latest_offer': {
    'id': 501,
    'match': id,
    'status': 'pending',
    'awaiting_party': 'traveler',
    'awaiting_user_id': 42,
    'allowed_actions': const ['accept', 'decline'],
    'expires_at': '2026-12-30T10:00:00Z',
    'currency': 'EUR',
    'traveler_reward_minor': 3000,
    'traveler_total_minor': 3000,
    'sender_total_minor': 3500,
    'sender_total_with_boost_minor': 3500,
    'platform_fee_minor': 500,
  },
  'created_at': '2026-12-24T08:00:00Z',
};

FakeBackend _backend(
  List<Map<String, dynamic>> rows, {
  List<Map<String, dynamic>> matches = const [],
  List<Map<String, dynamic>> deals = const [],
}) => discoveryBackend()
  ..on(
    'GET',
    '/api/notifications',
    FakeResponse(200, {'count': rows.length, 'next': null, 'results': rows}),
  )
  ..on('GET', '/api/matches', FakeResponse(200, matches))
  ..on('GET', '/api/deals', FakeResponse(200, deals));

void main() {
  testWidgets(
    'row shows title, about, next step and time; empty lines leave no blank Text',
    (tester) async {
      final semantics = tester.ensureSemantics();
      try {
        await pumpDiscovery(
          tester,
          const NotificationsScreen(),
          _backend([
            _row(
              id: 1,
              channel: 'match.in_transit',
              title: 'Karim has collected the parcel',
              about: 'Winter shoes · Paris → Algiers',
              nextStep: 'Follow the delivery in Wassla.',
              payload: const {'deal_id': 7},
            ),
            _row(
              id: 2,
              channel: 'chat.message.new',
              title: 'Amina sent you a photo',
              payload: const {'match_id': 77},
            ),
          ]),
        );

        expect(find.text('Karim has collected the parcel'), findsOneWidget);
        expect(find.text('Winter shoes · Paris → Algiers'), findsOneWidget);
        expect(find.text('Follow the delivery in Wassla.'), findsOneWidget);
        expect(find.text('Amina sent you a photo'), findsOneWidget);
        expect(find.text(''), findsNothing);

        final firstRowSemantics = find.bySemanticsLabel(
          'Karim has collected the parcel. '
          'Winter shoes · Paris → Algiers. '
          'Follow the delivery in Wassla.',
        );
        expect(firstRowSemantics, findsOneWidget);

        final secondRowSemantics = find.bySemanticsLabel(
          'Amina sent you a photo',
        );
        expect(secondRowSemantics, findsOneWidget);

        final textsInSecondColumn = find.descendant(
          of: find
              .ancestor(
                of: find.text('Amina sent you a photo'),
                matching: find.byType(Column),
              )
              .first,
          matching: find.byType(Text),
        );
        // Only title and time (no empty about or next_step).
        expect(textsInSecondColumn, findsNWidgets(2));
      } finally {
        semantics.dispose();
      }
    },
  );

  testWidgets('chat row shows avatar and opens the chat', (tester) async {
    final backend = _backend(
      [
        _row(
          id: 1,
          channel: 'chat.message.new',
          title: 'Sarah sent you a message',
          about: 'Documents · Paris → Algiers',
          payload: const {'match_id': 77},
        ),
      ],
      matches: [_offerMatch()],
    )..on('POST', '/api/notifications/1/read', const FakeResponse(204));

    await pumpDiscovery(
      tester,
      const NotificationsScreen(),
      backend,
      extraRoutes: [marker(Routes.chatThread, '/chat/thread/:matchId')],
    );

    expect(find.byType(AppAvatar), findsOneWidget);
    expect(find.text('Sarah sent you a message'), findsOneWidget);

    await tester.tap(find.text('Sarah sent you a message'));
    await tester.pumpAndSettle();

    expect(find.textContaining('at ${Routes.chatThread}'), findsOneWidget);
    expect(find.textContaining('{matchId: 77}'), findsOneWidget);
  });

  testWidgets('lead card shows title as page title, next step and button', (
    tester,
  ) async {
    final l = lookupL(const Locale('en'));
    final backend = _backend(
      [
        _row(
          id: 1,
          channel: 'offer.created',
          title: 'Sarah asks you to carry a parcel',
          about: 'Documents · Paris → Algiers',
          nextStep: 'Accept or decline.',
          payload: const {'match_id': 77, 'offer_id': 501},
        ),
      ],
      matches: [_offerMatch()],
    )..on('POST', '/api/notifications/1/read', const FakeResponse(204));

    await pumpDiscovery(
      tester,
      const NotificationsScreen(),
      backend,
      extraRoutes: [marker(Routes.negotiation, '/negotiation/:id')],
    );

    expect(find.text('Sarah asks you to carry a parcel'), findsOneWidget);
    expect(find.text(l.notificationsTitle), findsNothing);
    expect(find.text('Accept or decline.'), findsOneWidget);
    expect(find.text(l.notificationSeeAndReply), findsOneWidget);
    expect(find.text(l.notificationYouEarn('€30')), findsOneWidget);
    expect(find.text('Documents'), findsOneWidget);

    await tester.tap(find.text(l.notificationSeeAndReply));
    await tester.pumpAndSettle();

    expect(find.textContaining('at ${Routes.negotiation}'), findsOneWidget);
  });

  testWidgets('lead card shows about text when there is no parcel context', (
    tester,
  ) async {
    final l = lookupL(const Locale('en'));
    final bareMatch = {..._offerMatch(), 'parcel': null};
    final backend = _backend(
      [
        _row(
          id: 1,
          channel: 'offer.created',
          title: 'Sarah asks you to carry a parcel',
          about: 'Winter shoes · Paris → Algiers',
          nextStep: 'Accept or decline.',
          payload: const {'match_id': 77, 'offer_id': 501},
        ),
      ],
      matches: [bareMatch],
    );

    await pumpDiscovery(tester, const NotificationsScreen(), backend);

    expect(find.text('Sarah asks you to carry a parcel'), findsOneWidget);
    expect(find.text('Winter shoes · Paris → Algiers'), findsOneWidget);
    expect(find.text('Accept or decline.'), findsOneWidget);
    expect(find.text(l.notificationSeeAndReply), findsOneWidget);
  });

  testWidgets('unknown channel shows server title and is not tappable', (
    tester,
  ) async {
    final l = lookupL(const Locale('en'));
    await pumpDiscovery(
      tester,
      const NotificationsScreen(),
      _backend([
        _row(
          id: 1,
          channel: 'future.unknown_event',
          title: 'A new Wassla update',
          about: 'Something happened',
          nextStep: 'Open the app later.',
        ),
      ]),
    );

    expect(find.text('A new Wassla update'), findsOneWidget);
    expect(find.text('Something happened'), findsOneWidget);
    expect(find.text('Open the app later.'), findsOneWidget);
    expect(find.text(l.stateUnexpectedTitle), findsOneWidget);
    expect(find.byIcon(Icons.chevron_right_rounded), findsNothing);

    final inkWell = tester.widget<InkWell>(
      find.ancestor(
        of: find.text('A new Wassla update'),
        matching: find.byType(InkWell),
      ),
    );
    expect(inkWell.onTap, isNull);
  });

  group('360x740 long text layout', () {
    const longParcel =
        'Handcrafted wool winter coat wrapped inside a sturdy carton';
    const longFrom = 'Saint-Étienne-du-Rouvray';
    const longTo = 'Constantine-Centre-Ville';

    for (final locale in const [Locale('en'), Locale('ar')]) {
      for (final scale in const [1.0, 2.0]) {
        testWidgets('${locale.languageCode} at text scale $scale has no overflow', (
          tester,
        ) async {
          final isAr = locale.languageCode == 'ar';
          final title = isAr
              ? 'يطلب منك سارة نقل طرد: معطف شتوي مصنوع يدويًا من الصوف في صندوق متين'
              : 'Sarah asks you to carry a parcel: $longParcel';
          final about = isAr
              ? 'معطف شتوي مصنوع يدويًا من الصوف في صندوق متين · من $longFrom إلى $longTo'
              : '$longParcel · $longFrom → $longTo';
          final nextStep = isAr
              ? 'اقبل أو ارفض قبل انتهاء مهلة الطلب.'
              : 'Accept or decline before the request expires.';

          final backend = _backend(
            [
              _row(
                id: 1,
                channel: 'offer.created',
                title: title,
                about: about,
                nextStep: nextStep,
                payload: const {'match_id': 77, 'offer_id': 501},
              ),
              _row(
                id: 2,
                channel: 'match.in_transit',
                title: isAr
                    ? 'استلم كريم الطرد من نقطة الالتقاء المحددة مسبقًا'
                    : 'Karim has collected the parcel: $longParcel',
                about: about,
                nextStep: nextStep,
                payload: const {'deal_id': 7},
              ),
            ],
            matches: [
              _offerMatch(parcelTitle: longParcel, from: longFrom, to: longTo),
            ],
          );

          await pumpDiscovery(
            tester,
            const NotificationsScreen(),
            backend,
            locale: locale,
            device: DeviceProfile(
              name: '360x740@$scale',
              size: const Size(360, 740),
              textScale: scale,
            ),
          );

          expect(
            Directionality.of(tester.element(find.byType(NotificationsScreen))),
            isAr ? TextDirection.rtl : TextDirection.ltr,
          );
          expect(find.text(title), findsOneWidget);
          expect(tester.takeException(), isNull);
        });
      }
    }
  });
}
