/// The function that turns a trip's times and confirmed steps into a position.
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:shiptrip/domain/deal.dart';
import 'package:shiptrip/domain/progress.dart';
import 'package:shiptrip/domain/transport_mode.dart';
import 'package:shiptrip/domain/trip_position.dart';

DateTime _t(int hour, [int minute = 0, int day = 21]) =>
    DateTime.utc(2026, 12, day, hour, minute);

DealRoute _route({int legs = 1, TransportMode mode = TransportMode.flight}) =>
    DealRoute(
      basis: DealRouteBasis.fundedSnapshot,
      legs: [
        for (var i = 0; i < legs; i++)
          DealRouteLeg(legId: i + 1, position: i, mode: mode),
      ],
    );

TrackingEvent _event(
  ProgressKind kind, {
  DateTime? scheduled,
  DateTime? expected,
  DateTime? confirmed,
  bool skipped = false,
}) => TrackingEvent(
  kind: kind,
  state: confirmed != null
      ? ProgressEventState.confirmed
      : skipped
      ? ProgressEventState.notReported
      : ProgressEventState.pending,
  scheduledAt: scheduled,
  expectedAt: expected,
  confirmedAt: confirmed,
);

TrackingLeg _leg(TrackingEvent departed, TrackingEvent arrived, {int id = 1}) =>
    TrackingLeg(
      legId: id,
      position: id - 1,
      mode: TransportMode.flight,
      events: [departed, arrived],
    );

/// Leaves at 20:00, lands at 23:00.
TripPosition? _at(
  DateTime now, {
  DateTime? left,
  DateTime? landed,
  DateTime? leavesLater,
  DateTime? landsLater,
  TransportMode mode = TransportMode.flight,
}) => tripPosition(_route(mode: mode), [
  _leg(
    _event(
      ProgressKind.departed,
      scheduled: _t(20),
      expected: leavesLater,
      confirmed: left,
      skipped: landed != null && left == null,
    ),
    _event(
      ProgressKind.arrived,
      scheduled: _t(23),
      expected: landsLater,
      confirmed: landed,
    ),
  ),
], now);

void main() {
  test('before departure it waits at the start', () {
    final position = _at(_t(18))!;
    expect(position.moment, TripMoment.before);
    expect(position.progress, 0);
    expect(position.isLate, isFalse);
  });

  test('confirmed boarding is not flying until the departure time', () {
    expect(_at(_t(19, 44), left: _t(19, 40))!.moment, TripMoment.boarded);
    final flying = _at(_t(20, 30), left: _t(19, 40))!;
    expect(flying.moment, TripMoment.moving);
    expect(flying.departAt, _t(20));
  });

  test('a car confirmed gone early has gone', () {
    final position = _at(_t(19, 30), left: _t(19), mode: TransportMode.drive)!;
    expect(position.moment, TripMoment.moving);
    expect(position.progress, closeTo(0.125, 0.001));
  });

  test('in the air the share is the time gone by', () {
    final position = _at(_t(21, 30), left: _t(20))!;
    expect(position.moment, TripMoment.moving);
    expect(position.progress, closeTo(0.5, 0.001));
  });

  test('it never touches a stop without a confirmed step', () {
    expect(_at(_t(20, 1), left: _t(20))!.progress, 0.05);
    expect(_at(_t(22, 59), left: _t(20))!.progress, 0.93);
  });

  test('a later estimate is late, and the plane moves to the new time', () {
    final position = _at(_t(22), left: _t(20), landsLater: _t(0, 0, 22))!;
    expect(position.moment, TripMoment.moving);
    expect(position.isLate, isTrue);
    expect(position.plannedArriveAt, _t(23));
    expect(position.arriveAt, _t(0, 0, 22));
    expect(position.progress, closeTo(0.5, 0.001));
  });

  test('a later departure is late before it leaves', () {
    final position = _at(_t(20, 10), leavesLater: _t(21))!;
    expect(position.moment, TripMoment.before);
    expect(position.isLate, isTrue);
    expect(position.plannedDepartAt, _t(20));
  });

  test('an earlier estimate is not late', () {
    expect(_at(_t(21), left: _t(20), landsLater: _t(22))!.isLate, isFalse);
  });

  test('a departure nobody confirmed is waited for, not assumed', () {
    final position = _at(_t(20, 30))!;
    expect(position.moment, TripMoment.waitingToLeave);
    expect(position.progress, 0);
  });

  test('past the arrival time with no word it waits just before the end', () {
    for (final left in [null, _t(20)]) {
      final position = _at(_t(23, 5), left: left)!;
      expect(position.moment, TripMoment.waitingToArrive);
      expect(position.progress, lessThan(1));
    }
  });

  test('a confirmed arrival ends it, with the confirmed time', () {
    final position = _at(_t(23, 40), left: _t(20), landed: _t(23, 31))!;
    expect(position.moment, TripMoment.arrived);
    expect(position.progress, 1);
    expect(position.arriveAt, _t(23, 31));
    expect(position.isLate, isFalse);
  });

  test('landed counts when the departure was never reported', () {
    expect(_at(_t(23, 40), landed: _t(23, 31))!.moment, TripMoment.arrived);
  });

  group('nothing to say', () {
    test('without a route, steps, a time or a known vehicle', () {
      expect(tripPosition(null, const [], _t(21)), isNull);
      expect(tripPosition(_route(), const [], _t(21)), isNull);
      expect(_at(_t(21), mode: TransportMode.unknown), isNull);
      expect(
        tripPosition(_route(), [
          _leg(_event(ProgressKind.departed), _event(ProgressKind.arrived)),
        ], _t(21)),
        isNull,
      );
    });

    test('the route fills in a time the step does not carry', () {
      final route = DealRoute(
        basis: DealRouteBasis.fundedSnapshot,
        legs: [
          DealRouteLeg(
            legId: 1,
            position: 0,
            mode: TransportMode.drive,
            departAt: _t(20),
            arriveAt: _t(23),
          ),
        ],
      );
      final position = tripPosition(route, [
        _leg(_event(ProgressKind.departed), _event(ProgressKind.arrived)),
      ], _t(19));
      expect(position!.moment, TripMoment.before);
      expect(position.departAt, _t(20));
    });
  });

  group('several legs', () {
    TrackingLeg leg(int id, int from, int to, {bool done = false}) => _leg(
      _event(
        ProgressKind.departed,
        scheduled: _t(from),
        confirmed: done ? _t(from) : null,
      ),
      _event(
        ProgressKind.arrived,
        scheduled: _t(to),
        confirmed: done ? _t(to) : null,
      ),
      id: id,
    );

    test('it is about the first leg that has not ended', () {
      final position = tripPosition(_route(legs: 2), [
        leg(1, 8, 10, done: true),
        leg(2, 12, 15),
      ], _t(11))!;
      expect(position.legIndex, 1);
      expect(position.moment, TripMoment.before);
    });

    test('it has arrived only at the end of the last one', () {
      final position = tripPosition(_route(legs: 2), [
        leg(1, 8, 10, done: true),
        leg(2, 12, 15, done: true),
      ], _t(16))!;
      expect(position.legIndex, 1);
      expect(position.moment, TripMoment.arrived);
    });

    test('a leg skipped by a later report is behind the parcel', () {
      final position = tripPosition(_route(legs: 2), [
        _leg(
          _event(ProgressKind.departed, scheduled: _t(8), skipped: true),
          _event(ProgressKind.arrived, scheduled: _t(10), skipped: true),
        ),
        _leg(
          _event(
            ProgressKind.departed,
            scheduled: _t(12),
            confirmed: _t(12, 5),
          ),
          _event(ProgressKind.arrived, scheduled: _t(15)),
          id: 2,
        ),
      ], _t(13))!;
      expect(position.legIndex, 1);
      expect(position.moment, TripMoment.moving);
    });
  });
}
