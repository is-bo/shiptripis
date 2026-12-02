/// The clock arithmetic behind the posting form's quick chips.
///
/// Pure and separate from the screen so a test can drive it at a chosen
/// moment, and so every day boundary is built from calendar fields —
/// `DateTime(y, m, d + n, …)` — never by adding a Duration, which lands an
/// hour off across a daylight-saving change.
library;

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
