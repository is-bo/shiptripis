import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:web_socket_channel/io.dart';
import 'package:web_socket_channel/web_socket_channel.dart';

import '../env/app_config.dart';

typedef NotificationSocketEvent =
    void Function(Map<String, dynamic> event, String path);
typedef NotificationSocketConnected = void Function(String path);

/// [expiring] is the bearer of a connection about to end with it: the answer
/// is a newer one.
typedef NotificationSocketToken =
    Future<String?> Function({required bool refresh, String? expiring});
typedef NotificationSocketConnector =
    Future<NotificationSocketConnection> Function(
      Uri uri,
      Map<String, String> headers,
    );

abstract interface class NotificationSocketConnection {
  Stream<dynamic> get stream;
  Future<void> close();
}

/// Monotonic time since an arbitrary fixed origin.
typedef MonotonicClock = Duration Function();

class NotificationSocket {
  /// [elapsed] is the clock connection uptime is measured on. It must be
  /// monotonic — a wall-clock change must not make a connection look older
  /// or younger than it is — so by default it is a [Stopwatch].
  NotificationSocket({
    NotificationSocketConnector? connector,
    Random? random,
    Duration retryBase = const Duration(seconds: 1),
    MonotonicClock? elapsed,
  }) : _connector = connector ?? _connectIO,
       _random = random ?? Random(),
       _retryBase = retryBase,
       _elapsed = elapsed;

  static const paths = <String>['/ws/notifications', '/ws/chat'];

  /// How long a connection must stay open before its drop counts as a fresh
  /// failure rather than the next one in a streak.
  ///
  /// The backoff used to reset the moment a handshake succeeded. An endpoint
  /// that accepts and then drops at once — a restarting server behind the
  /// edge, a network that completes the upgrade and loses the flow — was then
  /// redialled every half second forever, and every one of those connects
  /// asked for a catch-up. Three server ping intervals is long enough to prove
  /// the connection carried traffic.
  static const stableAfter = Duration(seconds: 30);

  /// Client-side liveness. The server pings every 10 s, but answering pings
  /// does not tell the phone its own path died: after a network change a
  /// half-open socket could sit silent for many minutes while events were
  /// lost. A ping the peer does not answer within this interval closes the
  /// connection, which enters the normal reconnect-and-catch-up path.
  static const pingInterval = Duration(seconds: 20);

  final NotificationSocketConnector _connector;
  final Random _random;
  final Duration _retryBase;
  final MonotonicClock? _elapsed;
  final Stopwatch _clock = Stopwatch()..start();

  Duration _now() => _elapsed?.call() ?? _clock.elapsed;
  final Map<String, _EndpointState> _endpoints = {
    for (final path in paths) path: _EndpointState(),
  };

  bool _running = false;
  int _generation = 0;
  NotificationSocketToken? _accessToken;
  NotificationSocketEvent? _onEvent;
  NotificationSocketConnected? _onConnected;

  Future<void> start({
    required NotificationSocketToken accessToken,
    required NotificationSocketEvent onEvent,
    required NotificationSocketConnected onConnected,
  }) async {
    final generation = ++_generation;
    _running = true;
    _accessToken = accessToken;
    _onEvent = onEvent;
    _onConnected = onConnected;
    await _closeEndpoints();
    if (!_isCurrent(generation)) return;
    await Future.wait([for (final path in paths) _connect(path, generation)]);
  }

  /// Redials at once every endpoint that is waiting out a backoff, from a
  /// fresh streak. Live connections, and a dial already in progress, are left
  /// alone, so a healthy pair costs nothing.
  ///
  /// For a return to the app that never left the screen — the shade, Control
  /// Center — where the user may just have fixed the network the backoff was
  /// waiting on (up to 32 s).
  void reconnectIdle() {
    if (!_running) return;
    final generation = _generation;
    for (final MapEntry(key: path, value: endpoint) in _endpoints.entries) {
      final retry = endpoint.retry;
      if (endpoint.connection != null || retry == null) continue;
      retry.cancel();
      endpoint.retry = null;
      endpoint.attempt = 0;
      unawaited(_connect(path, generation));
    }
  }

  Future<void> stop() async {
    _running = false;
    _generation++;
    _accessToken = null;
    _onEvent = null;
    _onConnected = null;
    await _closeEndpoints();
  }

  Future<void> _closeEndpoints() async {
    final subscriptions = <StreamSubscription<dynamic>>[];
    final connections = <NotificationSocketConnection>[];
    final overlaps = <Future<void>>[];
    for (final endpoint in _endpoints.values) {
      final endOverlap = endpoint.endOverlap;
      if (endOverlap != null) overlaps.add(endOverlap());
      endpoint.retry?.cancel();
      endpoint.retry = null;
      final subscription = endpoint.subscription;
      if (subscription != null) subscriptions.add(subscription);
      endpoint.subscription = null;
      final connection = endpoint.connection;
      if (connection != null) connections.add(connection);
      endpoint.connection = null;
      endpoint.token = null;
      endpoint.attempt = 0;
      endpoint.connectedAt = null;
      endpoint.refreshBeforeConnect = false;
      endpoint.refreshedSinceConnected = false;
    }
    await Future.wait([
      ...overlaps,
      for (final subscription in subscriptions) subscription.cancel(),
      for (final connection in connections) connection.close(),
    ]);
  }

  Future<void> _connect(String path, int generation) async {
    final endpoint = _endpoints[path]!;
    if (!_isCurrent(generation) || endpoint.connection != null) return;

    final shouldRefresh = endpoint.refreshBeforeConnect;
    final String? token;
    try {
      token = await _accessToken?.call(refresh: shouldRefresh);
    } on Object {
      if (_isCurrent(generation)) _scheduleRetry(path, generation);
      return;
    }
    if (!_isCurrent(generation)) return;
    if (token == null || token.isEmpty) {
      if (shouldRefresh) endpoint.refreshBeforeConnect = true;
      _scheduleRetry(path, generation);
      return;
    }
    if (shouldRefresh) {
      endpoint.refreshBeforeConnect = false;
      endpoint.refreshedSinceConnected = true;
    }

    NotificationSocketConnection? connection;
    try {
      connection = await _open(path, token);
      if (!_isCurrent(generation)) {
        await connection.close();
        return;
      }
      _adopt(connection, token, path, generation);
      _onConnected?.call(path);
    } on Object {
      if (connection != null) await connection.close();
      if (!_isCurrent(generation)) return;
      if (!endpoint.refreshedSinceConnected) {
        endpoint.refreshBeforeConnect = true;
      } else if (endpoint.attempt >= 2) {
        endpoint.refreshBeforeConnect = true;
        endpoint.refreshedSinceConnected = false;
      }
      _scheduleRetry(path, generation);
    }
  }

  void _adopt(
    NotificationSocketConnection connection,
    String token,
    String path,
    int generation,
  ) {
    _endpoints[path]!
      ..connection = connection
      ..token = token
      ..connectedAt = _now()
      ..refreshBeforeConnect = false
      ..refreshedSinceConnected = false
      ..subscription = connection.stream.listen(
        (raw) => _handle(raw, path, generation),
        onDone: () => _disconnected(path, generation, connection),
        onError: (_) => _disconnected(path, generation, connection),
        cancelOnError: true,
      );
  }

  /// Opens the next connection before the server closes this one with its
  /// token. No event falls between the two, so nothing on screen is read
  /// again. If it fails, the old one ends on time and the usual retry follows.
  Future<void> _renew(String path, int generation) async {
    final endpoint = _endpoints[path]!;
    final old = endpoint.connection;
    final expiring = endpoint.token;
    final NotificationSocketConnection next;
    final String? token;
    try {
      token = await _accessToken?.call(refresh: false, expiring: expiring);
      if (token == null || token == expiring || !_isCurrent(generation)) return;
      next = await _open(path, token);
    } on Object {
      return;
    }
    if (!_isCurrent(generation) || !identical(endpoint.connection, old)) {
      await next.close();
      return;
    }
    final oldEvents = endpoint.subscription;
    _adopt(next, token, path, generation);
    unawaited(endpoint.endOverlap?.call());
    // What the server sent just before the swap may still be on its way.
    late final Timer overlap;
    Future<void> endOverlap() async {
      overlap.cancel();
      endpoint.endOverlap = null;
      await Future.wait([?oldEvents?.cancel(), ?old?.close()]);
    }

    overlap = Timer(const Duration(seconds: 5), endOverlap);
    endpoint.endOverlap = endOverlap;
  }

  Future<NotificationSocketConnection> _open(String path, String token) =>
      _connector(Uri.parse('${AppConfig.wsBaseUrl}$path'), {
        'Authorization': 'Bearer $token',
      });

  void _handle(dynamic raw, String path, int generation) {
    if (!_isCurrent(generation) || raw is! String) return;
    try {
      final decoded = jsonDecode(raw);
      if (decoded case {'type': 'auth.expiring'}) {
        unawaited(_renew(path, generation));
      } else if (decoded is Map) {
        _onEvent?.call(Map<String, dynamic>.from(decoded), path);
      }
    } on FormatException {
      // A malformed frame is ignored; every resource is reconciled over HTTP.
    }
  }

  void _disconnected(
    String path,
    int generation,
    NotificationSocketConnection connection,
  ) {
    final endpoint = _endpoints[path]!;
    if (!_isCurrent(generation) ||
        !identical(endpoint.connection, connection)) {
      return;
    }
    endpoint.subscription = null;
    endpoint.connection = null;
    final connectedAt = endpoint.connectedAt;
    endpoint.connectedAt = null;
    if (connectedAt != null && _now() - connectedAt >= stableAfter) {
      endpoint.attempt = 0;
    }
    unawaited(connection.close());
    _scheduleRetry(path, generation);
  }

  void _scheduleRetry(String path, int generation) {
    final endpoint = _endpoints[path]!;
    if (!_isCurrent(generation) || endpoint.retry != null) return;
    final exponent = endpoint.attempt > 5 ? 5 : endpoint.attempt;
    final ceiling = _retryBase.inMilliseconds * (1 << exponent);
    final floor = ceiling ~/ 2;
    final jitter = ceiling <= floor ? 0 : _random.nextInt(ceiling - floor + 1);
    endpoint.attempt++;
    endpoint.retry = Timer(Duration(milliseconds: floor + jitter), () {
      endpoint.retry = null;
      unawaited(_connect(path, generation));
    });
  }

  bool _isCurrent(int generation) => _running && generation == _generation;

  static Future<NotificationSocketConnection> _connectIO(
    Uri uri,
    Map<String, String> headers,
  ) async {
    final channel = IOWebSocketChannel.connect(
      uri,
      headers: headers,
      pingInterval: pingInterval,
      connectTimeout: AppConfig.connectTimeout,
    );
    try {
      await channel.ready;
    } on Object {
      unawaited(channel.stream.drain<void>().catchError((Object _) {}));
      try {
        await channel.sink.close();
      } on Object {
        // Preserve the handshake failure; reconnect owns recovery.
      }
      rethrow;
    }
    return _WebSocketConnection(channel);
  }
}

class _EndpointState {
  NotificationSocketConnection? connection;
  StreamSubscription<dynamic>? subscription;
  String? token;

  /// Closes the connection just replaced, while it still is open.
  Future<void> Function()? endOverlap;
  Timer? retry;
  Duration? connectedAt;
  int attempt = 0;
  bool refreshBeforeConnect = false;
  bool refreshedSinceConnected = false;
}

class _WebSocketConnection implements NotificationSocketConnection {
  _WebSocketConnection(this.channel);

  final WebSocketChannel channel;

  @override
  Stream<dynamic> get stream => channel.stream;

  @override
  Future<void> close() async => channel.sink.close();
}
