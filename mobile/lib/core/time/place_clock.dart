/// Wall-clock time at a place, so a journey leg reads and is entered in the
/// time of the city it leaves from or arrives in, whatever zone the phone is
/// in.
///
/// Two kinds of `DateTime` meet here and must never be mixed:
/// - an **instant**: a moment on the timeline, always handled in UTC, which is
///   what the server stores and what durations are added to;
/// - a **wall time**: the fields a clock at the place shows (year to minute).
///   Its `isUtc` flag means nothing and it is never converted with `toLocal`.
///
/// The zone is the IANA name the server sends with every place
/// (`time_zone`), always a canonical zone of the tz database, which is all the
/// bundled database holds. Without one, the device's own zone stands in, which
/// is how the app behaved before places carried a zone.
library;

// The full current database rather than the 10-year cut, which would stop
// applying summer time five years after the package's release.
import 'package:timezone/data/latest.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;

abstract final class PlaceClock {
  static bool _loaded = false;

  static tz.Location? _location(String? zone) {
    if (zone == null || zone.isEmpty) return null;
    if (!_loaded) {
      tzdata.initializeTimeZones();
      _loaded = true;
    }
    try {
      return tz.getLocation(zone);
    } on tz.LocationNotFoundException {
      return null;
    }
  }

  /// The instant meant by [wall] read on a clock in [zone], in UTC. Only the
  /// fields of [wall] count. A time that does not exist on that date (the hour
  /// skipped when clocks go forward) moves past the gap; a time that happens
  /// twice (the hour repeated when clocks go back) takes the first one.
  static DateTime instant(String? zone, DateTime wall) {
    final location = _location(zone);
    if (location == null) {
      return DateTime(
        wall.year,
        wall.month,
        wall.day,
        wall.hour,
        wall.minute,
      ).toUtc();
    }
    final asUtc = DateTime.utc(
      wall.year,
      wall.month,
      wall.day,
      wall.hour,
      wall.minute,
    );
    Duration offsetAt(DateTime instant) =>
        tz.TZDateTime.from(instant, location).timeZoneOffset;
    // The offsets in force a day either side cover any clock change near this
    // time; each one that really applies at its candidate instant is a reading.
    const day = Duration(days: 1);
    final readings =
        {offsetAt(asUtc.subtract(day)), offsetAt(asUtc.add(day))}
            .map(asUtc.subtract)
            .where(
              (candidate) => offsetAt(candidate) == asUtc.difference(candidate),
            )
            .toList()
          ..sort();
    if (readings.isNotEmpty) return readings.first;
    // A skipped time: the library moves it past the gap.
    final there = tz.TZDateTime(
      location,
      wall.year,
      wall.month,
      wall.day,
      wall.hour,
      wall.minute,
    );
    return DateTime.fromMicrosecondsSinceEpoch(
      there.microsecondsSinceEpoch,
      isUtc: true,
    );
  }

  /// What a clock in [zone] shows at [instant]: a `DateTime` whose fields are
  /// that wall time, ready for `DateFormat` or a date picker.
  static DateTime wall(String? zone, DateTime instant) {
    final location = _location(zone);
    if (location == null) return instant.toLocal();
    final there = tz.TZDateTime.from(instant, location);
    return DateTime.utc(
      there.year,
      there.month,
      there.day,
      there.hour,
      there.minute,
      there.second,
    );
  }

  /// Today's date at [zone], at midnight, for a date picker's first day.
  static DateTime today(String? zone, DateTime now) {
    final w = wall(zone, now);
    return DateTime(w.year, w.month, w.day);
  }

  /// Whether a clock in [zone] shows a different time from this phone at
  /// [instant]. Only then does a screen need to say whose time it shows.
  static bool differsFromDevice(String? zone, DateTime instant) {
    final location = _location(zone);
    if (location == null) return false;
    return tz.TZDateTime.from(instant, location).timeZoneOffset !=
        instant.toLocal().timeZoneOffset;
  }
}
