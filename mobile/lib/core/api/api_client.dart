/// The HTTP client every repository talks through.
///
/// Responsibilities, and nothing beyond them:
///
/// * attach the access token, and refresh it exactly once per burst of 401s
/// * normalise every non-2xx response into an [ApiException]
/// * retry idempotent reads on transient network failure, with jitter
/// * send an opted-in read once when several callers ask for it at once
/// * never log anything that could carry a handover code, a guest token, a
///   recipient's details or an auth token
///
/// It deliberately does **not** cache. Deal state, capacity and money are
/// authoritative on the server, and a stale cached copy of any of them is a
/// correctness bug rather than a performance win.
///
/// The verb surface is shape-explicit — [getObject], [getList], [postVoid] —
/// instead of one generic method. The API returns bare arrays from some
/// endpoints and objects from others, and naming the expected shape at the
/// call site turns a contract drift into a clear `ApiFailureKind.malformed`
/// rather than a cast error thrown from inside a model constructor.
library;

import 'dart:async';
import 'dart:io' show HttpClient;
import 'dart:math';

import 'package:dio/dio.dart';
import 'package:dio/io.dart';

import '../env/app_config.dart';
import '../session/session_core.dart';
import 'api_exception.dart';
import 'error_codes.dart';

typedef Json = Map<String, dynamic>;

/// The client of one sign-in, or of a guest when [sid] is null (rule R7).
///
/// It is built for the sign-in its container shows and asks the core for
/// that sign-in's bearer only. Once another sign-in (or none) is current, it
/// sends nothing more and drops the answers of what it sent: [SessionEnded].
class ApiClient {
  ApiClient({
    required SessionCore session,
    required String? sid,
    Dio? dio,
    String Function()? acceptLanguage,
    void Function()? onTermsRequired,
    void Function()? onDeletionRestricted,
  }) : _session = session,
       _sid = sid,
       _dio = dio ?? _keptAlive(),
       _acceptLanguage = acceptLanguage ?? _english,
       _onTermsRequired = onTermsRequired,
       _onDeletionRestricted = onDeletionRestricted {
    _dio.options = _dio.options.copyWith(
      baseUrl: AppConfig.apiBaseUrl,
      connectTimeout: AppConfig.connectTimeout,
      receiveTimeout: AppConfig.requestTimeout,
      sendTimeout: AppConfig.requestTimeout,
      headers: {
        'Content-Type': 'application/json',
        'Accept': 'application/json',
        // ngrok's free tier serves an HTML interstitial to anything it thinks
        // is a browser. Harmless elsewhere, and the difference between JSON
        // and an unparseable body when a dev tunnel is in play.
        'ngrok-skip-browser-warning': 'true',
      },
      // 4xx is data, not an exception: the domain envelope on a 409 is often
      // the most useful thing in the response. Non-2xx becomes a typed
      // failure in `_send` instead.
      validateStatus: (s) => s != null && s < 500,
    );
    _dio.interceptors.add(_auth);
  }

  static String _english() => 'en';

  /// Dio drops an idle connection after 3 seconds, so nearly every screen paid
  /// two extra round trips to connect again. The server keeps one 75 seconds.
  /// No limit on their number: Dio counts the wait for a free connection as a
  /// failure to connect, so a write behind slow reads would be refused.
  static Dio _keptAlive() => Dio()
    ..httpClientAdapter = IOHttpClientAdapter(
      createHttpClient: () =>
          HttpClient()..idleTimeout = const Duration(minutes: 1),
    );

  final Dio _dio;
  final SessionCore _session;
  final String? _sid;
  late final _auth = _AuthInterceptor(_dio, _session, _sid, _acceptLanguage);

  /// The language the app is showing, read at send time so a switch applies
  /// to the next request.
  final String Function() _acceptLanguage;

  /// Runs once per refused response that needs the current Terms accepted:
  /// the session account is read again, which moves the router to the Terms
  /// screen. One handler, not one per screen.
  final void Function()? _onTermsRequired;

  /// Runs when a limited account (deletion confirmed) tries something new, so
  /// the session reads `/api/me` again if it does not know it yet.
  final void Function()? _onDeletionRestricted;

  /// The bearer of this client's sign-in, while it is current: for the
  /// sockets, which do not go through Dio.
  String? get bearer => _sid == null ? null : _session.accessFor(_sid);

  /// A bearer newer than [used]: the current one when another request renewed
  /// it already, else a renewed one. Null once the sign-in has ended.
  Future<String?> bearerAfter(String used) async {
    final sid = _sid;
    if (sid != null && _session.accessFor(sid) == used) {
      await _auth._refreshOnce(sid, _session.current!.refresh);
    }
    return bearer;
  }

  /// Shared reads in flight, by write epoch, path and query.
  final Map<String, _SharedRead> _sharedReads = {};

  /// Moves when any write starts and again when it ends, so a read asked for
  /// after a write never shares one that began before it and may have missed
  /// its effect.
  int _writeEpoch = 0;

  /// Escape hatch for the two places that need the raw client: multipart
  /// uploads built elsewhere, and tests that install a mock adapter.
  Dio get raw => _dio;

  // ---------------------------------------------------------------------------
  // Reads
  // ---------------------------------------------------------------------------

  /// [share] lets identical reads in flight at the same time go out as one
  /// request (K5): the read joins one already in flight for the same sign-in,
  /// or starts one later shared reads may join. [fresh] still starts a new
  /// one, for a caller whose reason to ask — a live event — may postdate the
  /// read in flight. Only for small reads several callers ask for at once.
  Future<Json> getObject(
    String path, {
    Json? query,
    CancelToken? cancelToken,
    bool share = false,
    bool fresh = false,
  }) async {
    Future<dynamic> read(CancelToken? token) => _send(
      () => _dio.get<dynamic>(
        path,
        queryParameters: _clean(query),
        cancelToken: token,
      ),
      // Only reads are retried. Replaying a POST could double-charge a card
      // or burn one of five handover-code attempts.
      retries: 2,
    );
    return _expectObject(
      share
          ? await _shared(path, query, cancelToken, read, fresh: fresh)
          : await read(cancelToken),
      path,
    );
  }

  /// Several V1 list endpoints return a bare JSON array rather than a
  /// paginated envelope; others return `{"count", "results"}`. This unwraps
  /// both so repositories do not each re-implement the guess.
  Future<List<dynamic>> getList(
    String path, {
    Json? query,
    CancelToken? cancelToken,
  }) async {
    final data = await _send(
      () => _dio.get<dynamic>(
        path,
        queryParameters: _clean(query),
        cancelToken: cancelToken,
      ),
      retries: 2,
    );
    if (data is List) return data;
    if (data is Map) {
      final results = data['results'];
      if (results is List) return results;
    }
    throw _malformed('a list', data, path);
  }

  /// One page of a collection, in either of the server's two paging shapes.
  ///
  /// DRF envelopes (`{"count", "next", "results"}`) say whether more follows
  /// in the body; the K4 bare-array collections say it in `X-Next-Page`.
  /// [getList] reads only the first page of either, which is how a user with
  /// more than one page of Deals silently lost the older ones (K5).
  Future<ListPage> getListPage(
    String path, {
    Json? query,
    CancelToken? cancelToken,
  }) async {
    final response = await _sendResponse(
      () => _dio.get<dynamic>(
        path,
        queryParameters: _clean(query),
        cancelToken: cancelToken,
      ),
      retries: 2,
    );
    final data = response.data;
    if (data is List) {
      return ListPage(
        rows: data,
        hasNext: response.headers.value('x-next-page') != null,
        total: int.tryParse(response.headers.value('x-total-count') ?? ''),
      );
    }
    if (data is Map && data['results'] is List) {
      final count = data['count'];
      return ListPage(
        rows: data['results'] as List,
        hasNext: data['next'] != null,
        total: count is int ? count : null,
      );
    }
    throw _malformed('a list', data, path);
  }

  /// Every row of an account's own, naturally bounded collection.
  ///
  /// For sets that stay small by construction — current Deals, a sender's own
  /// requests, a traveller's own journeys — where a screen needs the whole set
  /// to be correct. Not for history or search: those page lazily. [maxPages]
  /// is a safety bound against a server that never stops saying "next"; at
  /// 100 rows a page it is far past any real account.
  ///
  /// Rows carrying an `id` appear once, first read wins: over newest-first
  /// page numbers, a row created between two reads pushes the rest down one,
  /// so the next page can repeat the last row of this one.
  Future<List<dynamic>> getAllPages(
    String path, {
    Json? query,
    int pageSize = 100,
    int maxPages = 10,
    CancelToken? cancelToken,
  }) async {
    final rows = <dynamic>[];
    final seen = <Object>{};
    for (var page = 1; page <= maxPages; page++) {
      final result = await getListPage(
        path,
        query: {...?query, 'page_size': pageSize, if (page > 1) 'page': page},
        cancelToken: cancelToken,
      );
      for (final row in result.rows) {
        final id = row is Map ? row['id'] : null;
        if (id == null || seen.add(id)) rows.add(row);
      }
      if (!result.hasNext) break;
    }
    return rows;
  }

  // ---------------------------------------------------------------------------
  // Writes
  // ---------------------------------------------------------------------------

  Future<Json> postObject(
    String path, {
    Object? body,
    Json? query,
    CancelToken? cancelToken,
  }) async => _expectObject(
    await _write(
      () => _dio.post<dynamic>(
        path,
        data: body,
        queryParameters: _clean(query),
        cancelToken: cancelToken,
      ),
    ),
    path,
  );

  /// Writes and returns the decoded JSON object, or null on 204.
  Future<Json?> postOptionalObject(
    String path, {
    Object? body,
    CancelToken? cancelToken,
  }) async {
    final response = await _writeResponse(
      () => _dio.post<dynamic>(path, data: body, cancelToken: cancelToken),
    );
    return response.statusCode == 204
        ? null
        : _expectObject(response.data, path);
  }

  /// For endpoints whose success is a 204, or whose body the caller ignores.
  Future<void> postVoid(
    String path, {
    Object? body,
    CancelToken? cancelToken,
  }) async {
    await _write(
      () => _dio.post<dynamic>(path, data: body, cancelToken: cancelToken),
    );
  }

  /// For `DELETE` endpoints, whose success is a 204.
  Future<void> deleteVoid(
    String path, {
    Json? query,
    CancelToken? cancelToken,
  }) async {
    await _write(
      () => _dio.delete<dynamic>(
        path,
        queryParameters: _clean(query),
        cancelToken: cancelToken,
      ),
    );
  }

  Future<Json> patchObject(
    String path, {
    Object? body,
    CancelToken? cancelToken,
  }) async => _expectObject(
    await _write(
      () => _dio.patch<dynamic>(path, data: body, cancelToken: cancelToken),
    ),
    path,
  );

  Future<Json> putObject(
    String path, {
    Object? body,
    CancelToken? cancelToken,
  }) async => _expectObject(
    await _write(
      () => _dio.put<dynamic>(path, data: body, cancelToken: cancelToken),
    ),
    path,
  );

  /// Multipart upload — parcel photos, dispute evidence, flight proof.
  ///
  /// [onProgress] drives a real progress bar. A 25 MiB video on a mobile
  /// connection needs one, and a spinner for ninety seconds is not a state.
  ///
  /// [method] is `POST` unless the endpoint replaces a resource, as the
  /// profile photo's `PUT` does.
  Future<Json> upload(
    String path, {
    required FormData form,
    String method = 'POST',
    Json? query,
    void Function(int sent, int total)? onProgress,
    CancelToken? cancelToken,
  }) async => _expectObject(
    await _write(
      () => _dio.request<dynamic>(
        path,
        data: form,
        queryParameters: _clean(query),
        cancelToken: cancelToken,
        onSendProgress: onProgress,
        options: Options(
          method: method,
          contentType: 'multipart/form-data',
          // An upload is bounded by bandwidth, not by server think-time.
          sendTimeout: const Duration(minutes: 5),
          receiveTimeout: const Duration(minutes: 2),
        ),
      ),
    ),
    path,
  );

  // ---------------------------------------------------------------------------
  // Plumbing
  // ---------------------------------------------------------------------------

  Future<dynamic> _send(
    Future<Response<dynamic>> Function() call, {
    int retries = 0,
  }) async => (await _sendResponse(call, retries: retries)).data;

  /// Every write goes through here, never retried and never shared.
  Future<dynamic> _write(Future<Response<dynamic>> Function() call) async =>
      (await _writeResponse(call)).data;

  Future<Response<dynamic>> _writeResponse(
    Future<Response<dynamic>> Function() call,
  ) async {
    _writeEpoch++;
    try {
      return await _sendResponse(call);
    } finally {
      _writeEpoch++;
    }
  }

  /// Joins an identical shared read in flight, or starts one.
  ///
  /// The read runs on its own token. Each caller may leave on its own
  /// [caller] token without cancelling it for the others; it is cancelled
  /// only once every caller has left, and then forgotten, so the next caller
  /// starts afresh. A failure reaches every caller and is never remembered.
  Future<dynamic> _shared(
    String path,
    Json? query,
    CancelToken? caller,
    Future<dynamic> Function(CancelToken token) read, {
    required bool fresh,
  }) {
    final key = '$_writeEpoch $path ${_clean(query)}';
    var shared = fresh ? null : _sharedReads[key];
    if (shared == null) {
      final created = shared = _SharedRead(CancelToken());
      _sharedReads[key] = created;
      created.result = read(created.token).whenComplete(() {
        if (identical(_sharedReads[key], created)) _sharedReads.remove(key);
      });
    }
    final joined = shared;
    return joined.join(
      caller,
      path: path,
      onAbandoned: () {
        if (identical(_sharedReads[key], joined)) _sharedReads.remove(key);
      },
    );
  }

  /// Sends [call] while this client's sign-in is current. A member's answer
  /// that arrives after that sign-in ended is dropped: it belongs to someone
  /// who has left. A guest's read carried no bearer and belongs to no
  /// sign-in, so a sign-in finishing meanwhile does not void its answer.
  Future<Response<dynamic>> _sendResponse(
    Future<Response<dynamic>> Function() call, {
    int retries = 0,
  }) async {
    final budget = Stopwatch()..start();
    var attempt = 0;
    while (true) {
      try {
        if (!_current) throw SessionEnded();
        final response = await call();
        if (_sid != null && !_current) throw SessionEnded();
        final status = response.statusCode ?? 0;
        if (status >= 200 && status < 300) return response;
        final failure = ApiException.fromResponse(response);
        if (_sid != null && failure.code == ApiErrorCode.termsRequired) {
          // After this answer, not inside it: the caller's failure goes out
          // first, then the account read opens the Terms screen.
          final onTermsRequired = _onTermsRequired;
          if (onTermsRequired != null) scheduleMicrotask(onTermsRequired);
        }
        if (_sid != null &&
            failure.code == ApiErrorCode.accountDeletionRestricted) {
          final onDeletionRestricted = _onDeletionRestricted;
          if (onDeletionRestricted != null) {
            scheduleMicrotask(onDeletionRestricted);
          }
        }
        throw failure;
      } on ApiException {
        rethrow;
      } catch (error, stack) {
        // Closed with its container, or failed after the end: either way it
        // belongs to a sign-in that has ended.
        if (_sid != null && !_current) throw SessionEnded();
        final failure = ApiException.from(error, stack);
        final canRetry =
            attempt < retries &&
            // A retry that starts after the budget is spent cannot finish
            // inside it. Stopping here is what bounds the whole read rather
            // than only each attempt of it.
            budget.elapsed < AppConfig.requestBudget &&
            (failure.kind == ApiFailureKind.offline ||
                failure.kind == ApiFailureKind.timeout);
        if (!canRetry) throw failure;

        // Exponential backoff with full jitter. Without the jitter every
        // screen that woke together on reconnect would retry in lockstep and
        // arrive at the server as one spike.
        final ceiling = 400 * (1 << attempt);
        await Future<void>.delayed(
          Duration(
            milliseconds: ceiling ~/ 2 + _random.nextInt(ceiling ~/ 2 + 1),
          ),
        );
        if (!_current) throw SessionEnded();
        attempt++;
      }
    }
  }

  static Json _expectObject(dynamic data, String path) {
    if (data is Map<String, dynamic>) return data;
    if (data is Map) return Map<String, dynamic>.from(data);
    // A 204 answering a POST whose caller wanted a body is a contract change
    // worth surfacing rather than silently treating as `{}`.
    throw _malformed('an object', data, path);
  }

  static ApiException _malformed(String expected, dynamic got, String path) {
    final route = _AuthInterceptor._isGuestEndpoint(path)
        ? 'guest payment'
        : path;
    return ApiException(
      kind: ApiFailureKind.malformed,
      code: ApiErrorCode.unknown,
      serverDetail:
          'Expected $expected from $route but received ${got.runtimeType}.',
    );
  }

  /// Drops null query values so `?kg=null` never reaches the server.
  static Json? _clean(Json? query) {
    if (query == null) return null;
    final out = <String, dynamic>{};
    for (final entry in query.entries) {
      if (entry.value != null) out[entry.key] = entry.value;
    }
    return out.isEmpty ? null : out;
  }

  bool get _current => _session.current?.sid == _sid;

  static final _random = Random();
}

/// One shared read in flight and the callers waiting on it.
class _SharedRead {
  _SharedRead(this.token);

  final CancelToken token;
  late final Future<dynamic> result;
  int _waiting = 0;
  int _joined = 0;

  Future<dynamic> join(
    CancelToken? caller, {
    required String path,
    required void Function() onAbandoned,
  }) {
    final done = Completer<dynamic>();
    _waiting++;
    _joined++;
    result.then(
      (data) {
        if (done.isCompleted) return;
        _waiting--;
        // Decoded JSON is mutable; callers of one read must not share it.
        done.complete(_joined > 1 ? _copy(data) : data);
      },
      onError: (Object error, StackTrace stack) {
        if (done.isCompleted) return;
        _waiting--;
        done.completeError(error, stack);
      },
    );
    caller?.whenCancel.then((_) {
      if (done.isCompleted) return;
      done.completeError(
        ApiException.from(
          DioException(
            requestOptions: RequestOptions(path: path),
            type: DioExceptionType.cancel,
          ),
        ),
      );
      if (--_waiting == 0) {
        onAbandoned();
        token.cancel();
      }
    });
    return done.future;
  }

  static dynamic _copy(dynamic value) => switch (value) {
    final Map<dynamic, dynamic> map => <String, dynamic>{
      for (final entry in map.entries) '${entry.key}': _copy(entry.value),
    },
    final List<dynamic> list => [for (final item in list) _copy(item)],
    _ => value,
  };
}

// ---------------------------------------------------------------------------
// Auth
// ---------------------------------------------------------------------------

class _AuthInterceptor extends Interceptor {
  _AuthInterceptor(this._dio, this._session, this._sid, this._acceptLanguage);

  final Dio _dio;
  final SessionCore _session;

  /// The sign-in of the client; null for a guest's.
  final String? _sid;

  /// Every request states the language whose names it wants back.
  final String Function() _acceptLanguage;

  /// Shared across every 401 in flight, so a burst of parallel requests
  /// rotates the refresh token once instead of racing and blacklisting it.
  Future<bool>? _refreshInFlight;
  String? _refreshSent;

  static const _authPaths = [
    '/api/auth/sign-in',
    '/api/auth/sign-up',
    '/api/auth/refresh',
    '/api/auth/oauth/',
    '/api/auth/password/reset/',
  ];

  static bool _isAuthEndpoint(String path) => _authPaths.any(path.contains);

  /// The guest payment surface is deliberately unauthenticated. Sending a
  /// signed-in user's bearer token to it would attach an identity the guest
  /// flow exists specifically not to have.
  static bool _isGuestEndpoint(String path) =>
      path.startsWith('/pay/guest/') || path.contains('/api/payments/guest/');

  /// The bearer comes from the core, and only while the client's sign-in is
  /// current: a request of a sign-in that ended is refused here rather than
  /// sent with anyone else's token.
  @override
  Future<void> onRequest(
    RequestOptions options,
    RequestInterceptorHandler handler,
  ) async {
    options.headers['Accept-Language'] = _acceptLanguage();
    final sid = _sid;
    if (sid == null ||
        _isAuthEndpoint(options.path) ||
        _isGuestEndpoint(options.path)) {
      return handler.next(options);
    }
    // A server refusing an upload's expired token cuts it off mid-body, so
    // the phone never reads the 401 that would renew it: renew first.
    final signIn = _session.current;
    final current = _session.accessFor(sid);
    if (options.data is FormData &&
        options.extra['st.retried'] != true &&
        signIn != null &&
        current != null &&
        _expiresSoon(current)) {
      try {
        await _refreshOnce(sid, signIn.refresh);
      } on DioException catch (failure) {
        return handler.reject(failure);
      }
    }
    final access = _session.accessFor(sid);
    if (access == null) return handler.reject(_ended(options));
    options.headers['Authorization'] = 'Bearer $access';
    handler.next(options);
  }

  @override
  Future<void> onResponse(
    Response<dynamic> response,
    ResponseInterceptorHandler handler,
  ) async {
    final request = response.requestOptions;
    final sid = _sid;
    final signIn = _session.current;
    if (response.statusCode != 401 ||
        sid == null ||
        _isAuthEndpoint(request.path) ||
        _isGuestEndpoint(request.path) ||
        request.extra['st.retried'] == true ||
        // The sign-in this answer belongs to has ended. Replaying it with the
        // next sign-in's bearer could perform the old member's action as the
        // new one.
        signIn == null ||
        signIn.sid != sid) {
      return handler.next(response);
    }

    // Another request may have refreshed while this 401 was in flight. If the
    // current token is already newer than the one we sent, just replay.
    if (request.headers['Authorization'] !=
        'Bearer ${_session.accessFor(sid)}') {
      return _resolveReplay(handler, response, sid);
    }

    final bool renewed;
    try {
      renewed = await _refreshOnce(sid, signIn.refresh);
    } on DioException catch (failure) {
      return handler.reject(failure);
    }
    if (renewed) return _resolveReplay(handler, response, sid);
    handler.next(response);
  }

  Future<void> _resolveReplay(
    ResponseInterceptorHandler handler,
    Response<dynamic> response,
    String sid,
  ) async {
    final request = response.requestOptions;
    // A profile photo replacement needs the member to press Retry (P3B).
    if (request.method == 'PUT' && request.path == '/api/me/photo') {
      return handler.next(response);
    }
    final access = _session.accessFor(sid);
    if (access == null) return handler.reject(_ended(request));
    request.extra['st.retried'] = true;
    request.headers['Authorization'] = 'Bearer $access';
    try {
      // Dio consumed the original multipart streams on the first send.
      if (request.data case final FormData form) request.data = form.clone();
      handler.resolve(await _dio.fetch<dynamic>(request));
    } on DioException catch (error) {
      handler.reject(error);
    } catch (error, stackTrace) {
      handler.reject(
        DioException(
          requestOptions: request,
          error: error,
          stackTrace: stackTrace,
        ),
      );
    }
  }

  static bool _expiresSoon(String access) {
    final expiry = SessionCore.expiryOf(access);
    return expiry != null &&
        DateTime.now().isAfter(expiry.subtract(const Duration(minutes: 1)));
  }

  static DioException _ended(RequestOptions request) => DioException(
    requestOptions: request,
    type: DioExceptionType.cancel,
    error: SessionEnded(),
  );

  /// One refresh at a time per refresh token sent. True when [sid] holds a
  /// new access token.
  Future<bool> _refreshOnce(String sid, String refresh) async {
    final active = _refreshInFlight;
    if (active != null && _refreshSent == refresh) {
      return active;
    }
    final future = _performRefresh(sid, refresh);
    _refreshInFlight = future;
    _refreshSent = refresh;
    try {
      return await future;
    } finally {
      if (identical(_refreshInFlight, future)) {
        _refreshInFlight = null;
        _refreshSent = null;
      }
    }
  }

  /// Sends [refresh] once. Only the server's refusal of it (401) ends the
  /// sign-in, and only while it is still the current token: a refusal that
  /// arrives after another refresh replaced it says nothing. No network, a
  /// throttle or a server error keeps the member signed in.
  Future<bool> _performRefresh(String sid, String refresh) async {
    const path = '/api/auth/refresh';
    final Response<dynamic> response;
    try {
      response = await _dio.post<dynamic>(
        path,
        data: {'refresh': refresh},
        options: Options(
          validateStatus: (status) => status == 200 || status == 401,
        ),
      );
    } on DioException catch (failure) {
      // Keep the failure and Retry-After, but never expose the refresh token.
      final request = RequestOptions(path: path);
      final reply = failure.response;
      throw DioException(
        requestOptions: request,
        type: failure.type,
        error: failure.error,
        response: reply == null
            ? null
            : Response<void>(
                requestOptions: request,
                statusCode: reply.statusCode,
                headers: reply.headers,
              ),
      );
    } on Object {
      return false;
    }
    if (response.statusCode == 401) {
      await _session.end(sid, EndReason.refused, refusedRefresh: refresh);
      return false;
    }
    final data = response.data;
    if (data is! Map) return false;
    final access = data['access'];
    if (access is! String || access.isEmpty) return false;
    final rotated = data['refresh'];
    try {
      return await _session.replaceTokens(
        sid,
        sentRefresh: refresh,
        access: access,
        refresh: rotated is String ? rotated : null,
      );
    } on Object {
      return false;
    }
  }
}

/// One page of rows and whether the server has another after it.
class ListPage {
  const ListPage({required this.rows, required this.hasNext, this.total});

  final List<dynamic> rows;
  final bool hasNext;

  /// The server's count of the whole collection, when it states one.
  final int? total;
}
