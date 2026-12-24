import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:shiptrip/core/push/notification_socket.dart';

void main() {
  test('opens notification and chat sockets with the latest token', () async {
    final paths = <String>[];
    final connections = <_FakeConnection>[];
    final socket = NotificationSocket(
      connector: (uri, headers) async {
        expect(headers['Authorization'], 'Bearer current-access');
        paths.add(uri.path);
        final connection = _FakeConnection();
        connections.add(connection);
        return connection;
      },
    );
    addTearDown(socket.stop);

    await socket.start(
      accessToken: ({required refresh, expiring}) async => 'current-access',
      onEvent: (_, _) {},
      onConnected: (_) {},
    );

    expect(paths.toSet(), NotificationSocket.paths.toSet());
    expect(connections, hasLength(2));
  });

  test('a delayed connect is closed and ignored after stop', () async {
    final pending = <Completer<NotificationSocketConnection>>[];
    final connected = <String>[];
    final socket = NotificationSocket(
      connector: (_, _) {
        final completer = Completer<NotificationSocketConnection>();
        pending.add(completer);
        return completer.future;
      },
    );

    final starting = socket.start(
      accessToken: ({required refresh, expiring}) async => 'old-account-token',
      onEvent: (_, _) {},
      onConnected: connected.add,
    );
    await Future<void>.delayed(Duration.zero);
    final stopping = socket.stop();
    final stale = [_FakeConnection(), _FakeConnection()];
    for (var index = 0; index < pending.length; index++) {
      pending[index].complete(stale[index]);
    }
    await Future.wait([starting, stopping]);

    expect(connected, isEmpty);
    expect(stale.every((connection) => connection.closed), isTrue);
  });

  test('failed handshakes refresh once before reconnecting', () async {
    final attempts = <String, int>{};
    final refreshFlags = <bool>[];
    final connected = <String>[];
    final socket = NotificationSocket(
      retryBase: Duration.zero,
      connector: (uri, _) async {
        final attempt = (attempts[uri.path] ?? 0) + 1;
        attempts[uri.path] = attempt;
        if (attempt == 1) throw StateError('rejected handshake');
        return _FakeConnection();
      },
    );
    addTearDown(socket.stop);

    await socket.start(
      accessToken: ({required refresh, expiring}) async {
        refreshFlags.add(refresh);
        return refresh ? 'rotated-access' : 'expired-access';
      },
      onEvent: (_, _) {},
      onConnected: connected.add,
    );
    await Future<void>.delayed(const Duration(milliseconds: 20));

    expect(attempts.values, everyElement(2));
    expect(refreshFlags.where((value) => value), hasLength(2));
    expect(connected.toSet(), NotificationSocket.paths.toSet());
  });

  group('when the server announces the end of the token', () {
    late List<_FakeConnection> opened;
    late List<String> connected;
    late List<Object?> events;
    late NotificationSocket socket;

    Future<void> start(Future<String?> Function(String expiring) renewed) {
      opened = [];
      connected = [];
      events = [];
      socket = NotificationSocket(
        connector: (uri, headers) async {
          final connection = _FakeConnection(
            uri.path,
            headers['Authorization']!,
          );
          opened.add(connection);
          return connection;
        },
      );
      addTearDown(() => socket.stop());
      return socket.start(
        accessToken: ({required refresh, expiring}) async =>
            expiring == null ? 'first' : renewed(expiring),
        onEvent: (event, _) => events.add(event['event_id']),
        onConnected: connected.add,
      );
    }

    testWidgets('the next connection opens first and nothing is read again', (
      tester,
    ) async {
      unawaited(start((expiring) async => 'after $expiring'));
      await tester.pump();
      final old = opened.first;
      old.receive('{"type":"auth.expiring"}');
      await tester.pump();

      final next = opened.last;
      expect(opened, hasLength(3));
      expect((next.path, next.bearer), (old.path, 'Bearer after first'));
      expect(connected, hasLength(2), reason: 'no catch-up was asked for');
      expect(old.closed, isFalse);

      old.receive('{"type":"chat.message.new","event_id":"late"}');
      next.receive('{"type":"chat.message.new","event_id":"new"}');
      await tester.pump();
      expect(events, ['late', 'new']);

      await tester.pump(const Duration(seconds: 5));
      expect((old.closed, next.closed), (true, false));
      // The replaced connection's end is not a disconnection.
      await tester.pump(const Duration(minutes: 1));
      expect(opened, hasLength(3));

      unawaited(socket.stop());
      await tester.pump();
      expect(opened.every((connection) => connection.closed), isTrue);
    });

    testWidgets('without a newer token the old connection simply runs out', (
      tester,
    ) async {
      var asked = 0;
      unawaited(
        start((expiring) async {
          asked++;
          if (asked == 1) throw StateError('no network');
          return expiring;
        }),
      );
      await tester.pump();
      for (final connection in [...opened]) {
        connection.receive('{"type":"auth.expiring"}');
      }
      await tester.pump(const Duration(seconds: 10));
      expect(asked, 2);
      expect(opened, hasLength(2));
      expect(opened.any((connection) => connection.closed), isFalse);
    });

    testWidgets('a sign-out just after the renewal closes both at once', (
      tester,
    ) async {
      unawaited(start((expiring) async => 'after $expiring'));
      await tester.pump();
      opened.first.receive('{"type":"auth.expiring"}');
      await tester.pump(const Duration(seconds: 1));
      expect(opened, hasLength(3));
      expect(opened.any((connection) => connection.closed), isFalse);

      unawaited(socket.stop());
      await tester.pump();

      expect(opened.every((connection) => connection.closed), isTrue);
    });

    testWidgets('a second renewal right after ends the first overlap', (
      tester,
    ) async {
      unawaited(start((expiring) async => 'after $expiring'));
      await tester.pump();
      final first = opened.first;
      first.receive('{"type":"auth.expiring"}');
      await tester.pump(const Duration(seconds: 1));
      final second = opened.last;
      second.receive('{"type":"auth.expiring"}');
      await tester.pump(const Duration(seconds: 1));

      expect(opened, hasLength(4));
      expect((first.closed, second.closed), (true, false));

      unawaited(socket.stop());
      await tester.pump();
      expect(opened.every((connection) => connection.closed), isTrue);
    });

    testWidgets('a sign-out during the renewal leaves nothing open', (
      tester,
    ) async {
      final token = Completer<String?>();
      unawaited(start((_) => token.future));
      await tester.pump();
      opened.first.receive('{"type":"auth.expiring"}');
      await tester.pump();
      unawaited(socket.stop());
      token.complete('newer');
      await tester.pump(const Duration(seconds: 10));
      expect(opened, hasLength(2));
      expect(opened.every((connection) => connection.closed), isTrue);
    });
  });

  test(
    'token storage errors enter bounded reconnect instead of escaping',
    () async {
      var tokenReads = 0;
      var connects = 0;
      final socket = NotificationSocket(
        retryBase: Duration.zero,
        connector: (_, _) async {
          connects++;
          return _FakeConnection();
        },
      );
      addTearDown(socket.stop);

      await socket.start(
        accessToken: ({required refresh, expiring}) async {
          tokenReads++;
          if (tokenReads <= 2) throw StateError('keystore unavailable');
          return 'access';
        },
        onEvent: (_, _) {},
        onConnected: (_) {},
      );
      await Future<void>.delayed(const Duration(milliseconds: 20));

      expect(tokenReads, greaterThanOrEqualTo(4));
      expect(connects, 2);
    },
  );
}

class _FakeConnection implements NotificationSocketConnection {
  _FakeConnection([this.path = '', this.bearer = '']);

  final String path;
  final String bearer;
  final _events = StreamController<dynamic>();
  bool closed = false;

  @override
  Stream<dynamic> get stream => _events.stream;

  void receive(String frame) => _events.add(frame);

  @override
  Future<void> close() async {
    if (closed) return;
    closed = true;
    unawaited(_events.close());
  }
}
