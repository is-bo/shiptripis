/// The clock arithmetic behind the posting form's quick chips.
///
/// Pure and separate from the screen so a test can drive it at a chosen
/// moment, and so every day boundary is built from calendar fields —
/// `DateTime(y, m, d + n, …)` — never by adding a Duration, which lands an
/// hour off across a daylight-saving change.
library;

import 'package:flutter/material.dart';

import '../../core/time/place_clock.dart';

/// A pickup window a chip fills in: from [start] until [end].
typedef PickupWindow = ({DateTime start, DateTime end});

/// What the three pickup chips would set at a given "now".
class PickupQuickWindows {
  const PickupQuickWindows({
    required this.today,
    required this.tomorrow,
    required this.next7,
  });

  /// Null once there is no quarter hour left before midnight.
  final PickupWindow? today;
  final PickupWindow tomorrow;
  final PickupWindow next7;
}

/// "Now", rounded up to the next quarter hour. A time already exactly on a
/// quarter hour stays where it is.
DateTime nextQuarterHour(DateTime now) {
  final onBoundary =
      now.minute % 15 == 0 &&
      now.second == 0 &&
      now.millisecond == 0 &&
      now.microsecond == 0;
  if (onBoundary) {
    return DateTime(now.year, now.month, now.day, now.hour, now.minute);
  }
  final minutes = ((now.minute ~/ 15) + 1) * 15;
  return minutes >= 60
      ? DateTime(now.year, now.month, now.day, now.hour + 1)
      : DateTime(now.year, now.month, now.day, now.hour, minutes);
}

PickupQuickWindows pickupQuickWindows(DateTime now) {
  final from = nextQuarterHour(now);
  final todayEnd = DateTime(now.year, now.month, now.day, 23, 59);
  return PickupQuickWindows(
    // After 23:45 the next quarter hour is midnight, so a window today
    // cannot exist any more.
    today: from.isBefore(todayEnd) ? (start: from, end: todayEnd) : null,
    tomorrow: (
      start: DateTime(now.year, now.month, now.day + 1, 8),
      end: DateTime(now.year, now.month, now.day + 1, 20),
    ),
    next7: (
      start: from,
      end: DateTime(now.year, now.month, now.day + 6, 23, 59),
    ),
  );
}

/// 23:59 on the day [daysAfter] days after [until]'s own calendar date.
DateTime deadlineEndOfDay(DateTime until, int daysAfter) =>
    DateTime(until.year, until.month, until.day + daysAfter, 23, 59);

/// The quick windows as instants, read on the clock of [zone]. Without a zone
/// the phone's own clock stands in; see [PlaceClock].
PickupQuickWindows pickupQuickWindowsIn(String? zone, DateTime now) {
  final windows = pickupQuickWindows(PlaceClock.wall(zone, now));
  PickupWindow convert(PickupWindow window) => (
    start: PlaceClock.instant(zone, window.start),
    end: PlaceClock.instant(zone, window.end),
  );
  final today = windows.today;
  return PickupQuickWindows(
    today: today == null ? null : convert(today),
    tomorrow: convert(windows.tomorrow),
    next7: convert(windows.next7),
  );
}

/// 23:59 on the day [daysAfter] days after [until]'s date in [zone], as an
/// instant. Only [until]'s calendar date in [zone] counts.
DateTime deadlineEndOfDayIn(String? zone, DateTime until, int daysAfter) =>
    PlaceClock.instant(
      zone,
      deadlineEndOfDay(PlaceClock.wall(zone, until), daysAfter),
    );

/// Picks a moment on the clock of [zone], and returns the instant that wall
/// time means there. Without a zone the phone's own clock stands in.
Future<DateTime?> pickMomentInZone(
  BuildContext context, {
  required DateTime? current,
  required DateTime? notBefore,
  required String? zone,
}) async {
  final now = DateTime.now();
  final floor = notBefore != null && notBefore.isAfter(now) ? notBefore : now;
  final seed = current != null && current.isAfter(now) ? current : floor;
  final initial = PlaceClock.wall(zone, seed.isBefore(floor) ? floor : seed);

  final date = await showDatePicker(
    context: context,
    initialDate: initial,
    firstDate: PlaceClock.today(zone, floor),
    lastDate: PlaceClock.today(zone, now.add(const Duration(days: 365))),
  );
  if (date == null || !context.mounted) return null;

  final time = await showTimePicker(
    context: context,
    initialTime: TimeOfDay.fromDateTime(initial),
  );
  if (time == null) return null;

  return PlaceClock.instant(
    zone,
    DateTime(date.year, date.month, date.day, time.hour, time.minute),
  );
}
