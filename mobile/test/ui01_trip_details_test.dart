/// UI-01: the shared trip itinerary, and the trip preview's own footer.
///
/// A trip's times are read on the clock of the city they belong to, so an
/// arrival in Algiers is never shown as though it happened in Paris. These
/// tests pin that, the date line that appears when the local day changes, the
/// parcel's highlighted part of a longer trip, and the layout on the smallest
/// phone and in Arabic at a large text scale.
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shiptrip/core/format/locale_formats.dart';
import 'package:shiptrip/design/tokens.dart';
import 'package:shiptrip/domain/transport_mode.dart';
import 'package:shiptrip/features/common/trip_details.dart';
import 'package:shiptrip/features/discovery/browse_screens.dart';

import 'support/discovery_harness.dart';
import 'support/fake_api.dart';
import 'support/harness.dart';

ItineraryStop _stop(
  String label, {
  String? country,
  String? zone,
  String? iata,
}) => ItineraryStop(
  label: label,
  countryCode: country,
  timeZone: zone,
  airportIata: iata,
);

Future<void> _pumpTimeline(
  WidgetTester tester,
  ItineraryTimeline timeline, {
  Locale locale = const Locale('en'),
  DeviceProfile device = DeviceProfile.android,
  Brightness brightness = Brightness.light,
}) async {
  await pumpApp(
    tester,
    Scaffold(
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(AppSpace.gutter),
        child: timeline,
      ),
    ),
    locale: locale,
    device: device,
    brightness: brightness,
  );
  await tester.pumpAndSettle();
}

void main() {
  setUpAll(LocaleFormats.ensureInitialized);

  testWidgets('a single-leg trip reads departure and final arrival', (
    tester,
  ) async {
    await _pumpTimeline(
      tester,
      ItineraryTimeline(
        stops: [
          _stop('Paris', country: 'FR', zone: 'Europe/Paris', iata: 'CDG'),
          _stop('Algiers', country: 'DZ', zone: 'Africa/Algiers', iata: 'ALG'),
        ],
        legs: [
          ItineraryLeg(
            mode: TransportMode.flight,
            departAt: DateTime.utc(2026, 9, 20, 10),
            arriveAt: DateTime.utc(2026, 9, 20, 14),
          ),
        ],
      ),
    );

    // Paris is two hours ahead of UTC in September and Algiers one.
    expect(find.text('Departure at 12:00'), findsOneWidget);
    expect(find.text('Final arrival at 15:00'), findsOneWidget);
    expect(find.text('Flight · 4h'), findsOneWidget);
    expect(find.text('Paris, France · CDG'), findsOneWidget);
    expect(find.text('Algiers, Algeria · ALG'), findsOneWidget);
  });

  testWidgets('a flight then a drive shows the transfer time', (tester) async {
    await _pumpTimeline(
      tester,
      ItineraryTimeline(
        stops: [
          _stop('Oran', country: 'DZ', zone: 'Africa/Algiers'),
          _stop('Marseille', country: 'FR', zone: 'Europe/Paris'),
          _stop('Lyon', country: 'FR', zone: 'Europe/Paris'),
        ],
        legs: [
          ItineraryLeg(
            mode: TransportMode.flight,
            departAt: DateTime.utc(2026, 9, 20, 7),
            arriveAt: DateTime.utc(2026, 9, 20, 9),
          ),
          ItineraryLeg(
            mode: TransportMode.drive,
            departAt: DateTime.utc(2026, 9, 20, 11, 20),
            arriveAt: DateTime.utc(2026, 9, 20, 12, 30),
          ),
        ],
      ),
    );

    expect(find.text('Transfer time: 2h 20m'), findsOneWidget);
    expect(find.text('Flight · 2h'), findsOneWidget);
    expect(find.text('Drive · 1h 10m'), findsOneWidget);
    // The country is named only where it changes: once in Algeria, once on
    // crossing into France, never again in Lyon.
    expect(find.text('Oran, Algeria'), findsOneWidget);
    expect(find.text('Marseille, France'), findsOneWidget);
    expect(find.text('Lyon'), findsOneWidget);
  });

  testWidgets('the transfer pill is readable on its fill in both themes', (
    tester,
  ) async {
    ItineraryTimeline transfer() => ItineraryTimeline(
      stops: [
        _stop('Oran', country: 'DZ', zone: 'Africa/Algiers'),
        _stop('Marseille', country: 'FR', zone: 'Europe/Paris'),
        _stop('Lyon', country: 'FR', zone: 'Europe/Paris'),
      ],
      legs: [
        ItineraryLeg(
          mode: TransportMode.flight,
          departAt: DateTime.utc(2026, 9, 20, 7),
          arriveAt: DateTime.utc(2026, 9, 20, 9),
        ),
        ItineraryLeg(
          mode: TransportMode.drive,
          departAt: DateTime.utc(2026, 9, 20, 11, 20),
          arriveAt: DateTime.utc(2026, 9, 20, 12, 30),
        ),
      ],
    );

    for (final brightness in [Brightness.light, Brightness.dark]) {
      await _pumpTimeline(tester, transfer(), brightness: brightness);
      final c = AppTheme.of(
        tester.element(find.byType(ItineraryTimeline)),
      ).colors;
      // The one container on the soft accent fill.
      final pill = find.byWidgetPredicate(
        (widget) =>
            widget is Container &&
            widget.decoration is BoxDecoration &&
            (widget.decoration! as BoxDecoration).color == c.accentSoft,
      );
      expect(pill, findsOneWidget, reason: '$brightness fill');
      expect(
        tester
            .widget<Text>(
              find.descendant(
                of: pill,
                matching: find.text('Transfer time: 2h 20m'),
              ),
            )
            .style
            ?.color,
        c.textPrimary,
        reason: '$brightness label',
      );
      expect(
        tester
            .widget<Icon>(
              find.descendant(
                of: pill,
                matching: find.byIcon(Icons.schedule_rounded),
              ),
            )
            .color,
        c.textPrimary,
        reason: '$brightness icon',
      );
    }
  });

  testWidgets('an overnight leg prints a second date line', (tester) async {
    await _pumpTimeline(
      tester,
      ItineraryTimeline(
        stops: [
          _stop('Paris', country: 'FR', zone: 'Europe/Paris'),
          _stop('Algiers', country: 'DZ', zone: 'Africa/Algiers'),
        ],
        legs: [
          ItineraryLeg(
            mode: TransportMode.flight,
            departAt: DateTime.utc(2026, 9, 20, 20),
            arriveAt: DateTime.utc(2026, 9, 21, 1),
          ),
        ],
      ),
    );

    expect(find.text('Sun, Sep 20'), findsOneWidget);
    expect(find.text('Mon, Sep 21'), findsOneWidget);
    expect(find.text('Departure at 22:00'), findsOneWidget);
    expect(find.text('Final arrival at 02:00'), findsOneWidget);
  });

  testWidgets('each time is read on its own city clock', (tester) async {
    await _pumpTimeline(
      tester,
      ItineraryTimeline(
        stops: [
          _stop('Paris', country: 'FR', zone: 'Europe/Paris'),
          _stop('Algiers', country: 'DZ', zone: 'Africa/Algiers'),
        ],
        legs: [
          ItineraryLeg(
            mode: TransportMode.flight,
            // Summer: Paris is UTC+2, Algiers UTC+1 all year, so the two
            // clocks show different times for the same instants.
            departAt: DateTime.utc(2026, 7, 1, 10),
            arriveAt: DateTime.utc(2026, 7, 1, 12),
          ),
        ],
      ),
    );

    expect(find.text('Departure at 12:00'), findsOneWidget);
    expect(find.text('Final arrival at 13:00'), findsOneWidget);
    expect(find.text('Times are local to each city'), findsOneWidget);
  });

  testWidgets('the parcel\'s part is marked at both ends', (tester) async {
    await _pumpTimeline(
      tester,
      ItineraryTimeline(
        stops: [
          _stop('Algiers', country: 'DZ', zone: 'Africa/Algiers'),
          _stop('Marseille', country: 'FR', zone: 'Europe/Paris'),
          _stop('Lyon', country: 'FR', zone: 'Europe/Paris'),
        ],
        legs: [
          ItineraryLeg(mode: TransportMode.flight),
          ItineraryLeg(mode: TransportMode.drive),
        ],
        parcelPart: (first: 0, last: 1),
      ),
    );

    expect(find.text('Your parcel boards here'), findsOneWidget);
    expect(find.text('Your parcel gets off here'), findsOneWidget);
  });

  testWidgets('a trip that continues says so and has no final arrival', (
    tester,
  ) async {
    await _pumpTimeline(
      tester,
      ItineraryTimeline(
        stops: [
          _stop('Algiers', country: 'DZ', zone: 'Africa/Algiers'),
          _stop('Marseille', country: 'FR', zone: 'Europe/Paris'),
        ],
        legs: [
          ItineraryLeg(
            mode: TransportMode.flight,
            departAt: DateTime.utc(2026, 9, 20, 8),
            arriveAt: DateTime.utc(2026, 9, 20, 10),
          ),
        ],
        continuesBefore: true,
        continuesAfter: true,
      ),
    );

    expect(find.text('The trip starts earlier'), findsOneWidget);
    expect(find.text('The trip continues after'), findsOneWidget);
    expect(find.text('Arrival at 12:00'), findsOneWidget);
    expect(find.textContaining('Final arrival'), findsNothing);
  });

  testWidgets('six long stops hold at 320 px and in Arabic at 1.3x', (
    tester,
  ) async {
    ItineraryTimeline longTrip(Locale locale) => ItineraryTimeline(
      stops: [
        _stop(
          locale.languageCode == 'ar'
              ? 'عين البنيان ولاية تيزي وزو'
              : 'Ait Bouaddou, Tizi Ouzou Province',
          country: 'DZ',
          zone: 'Africa/Algiers',
          iata: 'ALG',
        ),
        _stop(
          locale.languageCode == 'ar'
              ? 'سانت إتيان دو روفريه'
              : 'Saint-Etienne-du-Rouvray',
          country: 'FR',
          zone: 'Europe/Paris',
        ),
        _stop(
          locale.languageCode == 'ar' ? 'أيكس أون بروفانس' : 'Aix-en-Provence',
          country: 'FR',
          zone: 'Europe/Paris',
          iata: 'MRS',
        ),
        _stop(
          locale.languageCode == 'ar' ? 'كليرمون فيران' : 'Clermont-Ferrand',
          country: 'FR',
          zone: 'Europe/Paris',
        ),
        _stop(
          locale.languageCode == 'ar'
              ? 'فيلنوف دو لافال'
              : 'Villeneuve-de-la-Vallee',
          country: 'FR',
          zone: 'Europe/Paris',
        ),
        _stop(
          locale.languageCode == 'ar' ? 'بورغ أون بريس' : 'Bourg-en-Bresse',
          country: 'FR',
          zone: 'Europe/Paris',
        ),
      ],
      legs: [
        for (var i = 0; i < 5; i++)
          ItineraryLeg(
            mode: i.isEven ? TransportMode.flight : TransportMode.drive,
            departAt: DateTime.utc(2026, 9, 20, 8 + i * 3),
            arriveAt: DateTime.utc(2026, 9, 20, 10 + i * 3),
          ),
      ],
      parcelPart: (first: 1, last: 4),
    );

    await _pumpTimeline(
      tester,
      longTrip(const Locale('en')),
      device: DeviceProfile.smallAndroid,
    );
    expect(tester.takeException(), isNull);

    await _pumpTimeline(
      tester,
      longTrip(const Locale('ar')),
      locale: const Locale('ar'),
      device: const DeviceProfile(
        name: 'Arabic 320x640 at 1.3x',
        size: Size(320, 640),
        textScale: 1.3,
      ),
    );
    expect(tester.takeException(), isNull);
    expect(
      Directionality.of(tester.element(find.byType(ItineraryTimeline))),
      TextDirection.rtl,
    );
  });

  testWidgets('the preview footer posts a parcel for the route', (
    tester,
  ) async {
    final backend = discoveryBackend()
      ..on(
        'GET',
        '/api/discovery/trips',
        discoveryPage([tripCardFixture(11, name: 'Nadia')]),
      );
    await pumpDiscovery(tester, const BrowseTripsScreen(), backend);

    await tester.tap(find.text('Nadia'));
    await tester.pumpAndSettle();

    expect(find.text('Nadia is going to Algiers'), findsOneWidget);
    expect(find.text('Post a parcel for this route'), findsOneWidget);

    await tester.tap(find.text('Post a parcel for this route'));
    await tester.pumpAndSettle();

    // The page answered PostForRoute, which opens the request form on the
    // trip's own route.
    expect(find.textContaining('at request-create'), findsOneWidget);
  });
}
