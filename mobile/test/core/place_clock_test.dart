// Journey times are entered and read in the clock of the city a leg leaves
// from or arrives in, whatever zone the phone is in. These cases pin the
// arithmetic: summer and winter time, a zone with no summer time, the hour
// skipped and the hour repeated on a clock change, an overnight leg across
// zones and a leg that spans a clock change.

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shiptrip/core/format/locale_formats.dart';
import 'package:shiptrip/core/time/place_clock.dart';

const _paris = 'Europe/Paris';
const _algiers = 'Africa/Algiers';
const _canary = 'Atlantic/Canary';

void main() {
  setUpAll(LocaleFormats.ensureInitialized);

  group('PlaceClock.instant reads a wall time in the place zone', () {
    test('Paris in summer is two hours ahead of UTC', () {
      expect(
        PlaceClock.instant(_paris, DateTime(2026, 7, 10, 8)),
        DateTime.utc(2026, 7, 10, 6),
      );
    });

    test('Paris in winter is one hour ahead of UTC', () {
      expect(
        PlaceClock.instant(_paris, DateTime(2026, 1, 10, 8)),
        DateTime.utc(2026, 1, 10, 7),
      );
    });

    test('Algiers keeps one hour ahead all year', () {
      expect(
        PlaceClock.instant(_algiers, DateTime(2026, 7, 10, 8)),
        DateTime.utc(2026, 7, 10, 7),
      );
      expect(
        PlaceClock.instant(_algiers, DateTime(2026, 1, 10, 8)),
        DateTime.utc(2026, 1, 10, 7),
      );
    });

    test('the Canary Islands run an hour behind mainland Spain', () {
      expect(
        PlaceClock.instant(_canary, DateTime(2026, 7, 10, 8)),
        DateTime.utc(2026, 7, 10, 7),
      );
      expect(
        PlaceClock.instant('Europe/Madrid', DateTime(2026, 7, 10, 8)),
        DateTime.utc(2026, 7, 10, 6),
      );
    });

    test('only the wall fields count, not the isUtc flag', () {
      expect(
        PlaceClock.instant(_paris, DateTime.utc(2026, 7, 10, 8)),
        DateTime.utc(2026, 7, 10, 6),
      );
    });

    test('a time skipped when clocks go forward moves past the gap', () {
      // 29 March 2026: Paris jumps from 02:00 to 03:00.
      expect(
        PlaceClock.instant(_paris, DateTime(2026, 3, 29, 2, 30)),
        DateTime.utc(2026, 3, 29, 1, 30),
      );
    });

    test('a time repeated when clocks go back takes the first one', () {
      // 25 October 2026: Paris reads 02:30 at 00:30 UTC and again at 01:30.
      expect(
        PlaceClock.instant(_paris, DateTime(2026, 10, 25, 2, 30)),
        DateTime.utc(2026, 10, 25, 0, 30),
      );
    });

    test('no zone falls back to the phone clock', () {
      final wall = DateTime(2026, 7, 10, 8, 15);
      expect(PlaceClock.instant(null, wall), wall.toUtc());
      expect(PlaceClock.instant('', wall), wall.toUtc());
      expect(PlaceClock.instant('Not/AZone', wall), wall.toUtc());
    });
  });

  group('PlaceClock.wall shows the place clock at an instant', () {
    test('round trip through every launch zone', () {
      for (final zone in const [
        _paris,
        _algiers,
        _canary,
        'Europe/Madrid',
        'Europe/Berlin',
        'America/Cayenne',
        'America/Martinique',
        'America/Puerto_Rico',
        'Asia/Dubai',
        'Africa/Nairobi',
      ]) {
        final wall = DateTime.utc(2026, 11, 3, 21, 45);
        expect(
          PlaceClock.wall(zone, PlaceClock.instant(zone, wall)),
          wall,
          reason: zone,
        );
      }
    });

    test('an overnight flight lands on the next calendar day', () {
      // Leaves Algiers 23:30, flies 2 h 30, lands in Paris (summer time).
      final departs = PlaceClock.instant(
        _algiers,
        DateTime(2026, 7, 10, 23, 30),
      );
      final lands = departs.add(const Duration(hours: 2, minutes: 30));
      expect(PlaceClock.wall(_paris, lands), DateTime.utc(2026, 7, 11, 3));
    });

    test('a leg that spans a clock change keeps its real duration', () {
      // Drives off from Paris at 01:00 on the night clocks go forward, for
      // three hours of driving: the Paris clock then reads 05:00.
      final departs = PlaceClock.instant(_paris, DateTime(2026, 3, 29, 1));
      final arrives = departs.add(const Duration(hours: 3));
      expect(PlaceClock.wall(_paris, arrives), DateTime.utc(2026, 3, 29, 5));
      expect(arrives.difference(departs), const Duration(hours: 3));
    });

    test(
      'a flight from Paris to the Canaries shows each end in its own time',
      () {
        final departs = PlaceClock.instant(_paris, DateTime(2026, 7, 10, 10));
        final lands = departs.add(const Duration(hours: 4));
        expect(PlaceClock.wall(_paris, departs), DateTime.utc(2026, 7, 10, 10));
        expect(PlaceClock.wall(_canary, lands), DateTime.utc(2026, 7, 10, 13));
      },
    );

    test('no zone shows the phone clock', () {
      final instant = DateTime.utc(2026, 7, 10, 6);
      expect(PlaceClock.wall(null, instant), instant.toLocal());
    });
  });

  test('today is the date at the place, not on the phone', () {
    final now = DateTime.utc(2026, 7, 10, 23);
    expect(PlaceClock.today('Pacific/Kiritimati', now), DateTime(2026, 7, 11));
    expect(PlaceClock.today('America/Cayenne', now), DateTime(2026, 7, 10));
  });

  test('differsFromDevice compares the place offset with the phone', () {
    final instant = DateTime.utc(2026, 7, 10, 12);
    expect(PlaceClock.differsFromDevice(null, instant), isFalse);
    expect(
      PlaceClock.differsFromDevice('Asia/Tokyo', instant),
      instant.toLocal().timeZoneOffset != const Duration(hours: 9),
    );
  });

  group('LocaleFormats prints the place clock when given a zone', () {
    const en = Locale('en');
    const fr = Locale('fr');
    final lateEvening = DateTime.utc(2026, 7, 10, 22, 30);

    test('time and date roll over at the place', () {
      expect(LocaleFormats.time(fr, lateEvening, zone: _paris), '00:30');
      expect(LocaleFormats.time(fr, lateEvening, zone: _canary), '23:30');
      expect(LocaleFormats.dayMonth(en, lateEvening, zone: _paris), 'Jul 11');
      expect(LocaleFormats.dayMonth(en, lateEvening, zone: _canary), 'Jul 10');
    });

    test('a range on one day at the place prints the day once', () {
      expect(
        LocaleFormats.range(
          fr,
          DateTime.utc(2026, 7, 10, 6),
          DateTime.utc(2026, 7, 10, 9),
          zone: _paris,
        ),
        '10 juil., 08:00–11:00',
      );
    });

    test('without a zone the phone clock is used, as before', () {
      expect(
        LocaleFormats.time(fr, lateEvening),
        LocaleFormats.time(fr, lateEvening.toLocal()),
      );
    });
  });
}
