/// Source-independent state and reconciliation for one chat thread.
library;

import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/legacy.dart' show ChangeNotifierProvider;
import 'package:image_picker/image_picker.dart';

import '../../app/app_state.dart';
import '../../core/api/api_exception.dart';
import '../../core/api/error_codes.dart';
import '../../core/live/live_updates.dart';
import '../../core/session/session.dart';
import '../../data/repositories.dart';
import '../../domain/chat.dart';
import 'chat_outbox.dart';
import 'chat_photo.dart';
import 'chat_source.dart';

typedef ChatLiveRegistrar = VoidCallback Function(VoidCallback callback);

final chatThreadControllerProvider = ChangeNotifierProvider.autoDispose
    .family<ChatThreadController, int>((ref, matchId) {
      final accountId = ref.watch(
        sessionProvider.select(
          (session) => session is SessionSignedIn ? session.account.id : null,
        ),
      );
      final outbox = ref.read(chatOutboxProvider);
      return ChatThreadController(
        source: MatchChatSource(
          matchId: matchId,
          repository: ref.watch(chatRepositoryProvider),
        ),
        accountId: accountId,
        outbox: outbox,
        registerLive: (callback) => ref
            .read(liveUpdatesProvider)
            .register(LiveResource.chat(matchId), callback),
        // Reading a conversation resolves its chat notifications server-side,
        // so the bell has to be re-read with the thread list. Chat is the
        // highest-volume channel; refreshing only the list is what left the
        // badge counting messages the user had already read.
        invalidateThreads: () => ref
          ..invalidate(chatThreadsProvider)
          ..invalidate(unreadNotificationsProvider),
      );
    });

final supportChatSourceProvider = Provider.autoDispose<SupportChatSource>(
  (ref) => SupportChatSource(repository: ref.watch(supportRepositoryProvider)),
);

final supportThreadControllerProvider =
    ChangeNotifierProvider.autoDispose<ChatThreadController>((ref) {
      final accountId = ref.watch(
        sessionProvider.select(
          (session) => session is SessionSignedIn ? session.account.id : null,
        ),
      );
      final outbox = ref.read(chatOutboxProvider);
      return ChatThreadController(
        source: ref.watch(supportChatSourceProvider),
        accountId: accountId,
        outbox: outbox,
        registerLive: (callback) => ref
            .read(liveUpdatesProvider)
            .register(const LiveResource.supportChat(), callback),
        invalidateThreads: () => ref
          ..invalidate(supportChatProvider)
          ..invalidate(unreadNotificationsProvider),
      );
    });

/// Owns delivered messages and reconciliation for one account and [ChatSource],
/// delegating outgoing messages and retries to [ChatOutbox].
///
/// Delivered messages are keyed only by their server id. This makes replayed
/// websocket notifications and HTTP pages harmless while preserving two
/// legitimate messages that happen to have the same sender, body and time.
class ChatThreadController extends ChangeNotifier {
  ChatThreadController({
    required this.source,
    required this.accountId,
    required ChatOutbox outbox,
    required ChatLiveRegistrar registerLive,
    required VoidCallback invalidateThreads,
  }) : _outbox = outbox,
       _invalidateThreads = invalidateThreads {
    if (accountId == null) {
      _initialLoading = false;
      initialLoad = Future<void>.value();
      return;
    }
    _outbox.addListener(_onOutboxChanged);
    _outcomeSub = _outbox.outcomes.listen(_onOutboxOutcome);
    _unsubscribeLive = registerLive(_onLiveChanged);
    initialLoad = _loadInitial();
  }

  static const int latestWindowSize = 50;
  static const int deltaPageSize = 200;

  final ChatSource source;
  final int? accountId;
  final ChatOutbox _outbox;
  final VoidCallback _invalidateThreads;

  final Map<int, ChatMessage> _delivered = <int, ChatMessage>{};
  final List<ChatMessagePage> _deferredPages = <ChatMessagePage>[];
  final Set<CancelToken> _readTokens = <CancelToken>{};
  final Map<String, Completer<Object?>> _sendWaiters = {};

  VoidCallback? _unsubscribeLive;
  StreamSubscription<ChatOutboxOutcome>? _outcomeSub;
  late final Future<void> initialLoad;
  Future<void>? _reconcileFuture;
  bool _reconcileQueued = false;
  bool _active = true;
  bool _initialLoading = true;
  bool _loadingOlder = false;
  bool _hasMoreOlder = false;
  int _reconcileCursor = 0;
  Object? _initialError;
  ChatEligibility? _eligibility;
  ChatBlockReason _sendBlock = ChatBlockReason.ok;

  String get conversationKey => source.conversationKey;
  ChatEligibility? get eligibility => _eligibility;
  Object? get initialError => _initialError;
  bool get isInitialLoading => _initialLoading;
  bool get isLoadingOlder => _loadingOlder;
  bool get hasMoreOlder => _hasMoreOlder;
  bool get isSending => _outbox.hasInFlight(conversationKey);
  bool get hasOfflineWaiting => _outbox.hasOfflineWaiting(conversationKey);
  ChatBlockReason get sendBlock => _sendBlock;
  bool get canSend =>
      _eligibility?.eligible == true && _sendBlock == ChatBlockReason.ok;
  int get latestMessageId => _highestId;

  List<ChatMessage> get messages {
    final result = _delivered.values.toList(growable: false);
    result.sort((a, b) => a.id.compareTo(b.id));
    return result;
  }

  List<PendingChatMessage> get pendingMessages =>
      List<PendingChatMessage>.unmodifiable(
        _outbox.pendingFor(conversationKey),
      );

  int get _highestId =>
      _delivered.isEmpty ? 0 : _delivered.keys.reduce((a, b) => a > b ? a : b);

  int? get _lowestId => _delivered.isEmpty
      ? null
      : _delivered.keys.reduce((a, b) => a < b ? a : b);

  Future<void> reload() async {
    if (!_active || accountId == null) return;
    for (final token in _readTokens.toList(growable: false)) {
      token.cancel('chat reload');
    }
    _readTokens.clear();
    _initialError = null;
    _initialLoading = true;
    notifyListeners();
    await _loadInitial();
  }

  Future<void> _loadInitial() async {
    final token = CancelToken();
    _readTokens.add(token);
    try {
      final eligibility = await source.eligibility(cancelToken: token);
      if (!_accepts(token)) return;

      _eligibility = eligibility;
      _sendBlock = eligibility.eligible
          ? ChatBlockReason.ok
          : eligibility.reason;
      if (!eligibility.canReadHistory) {
        _delivered.clear();
        _reconcileCursor = 0;
        _hasMoreOlder = false;
        return;
      }

      final page = await source.messages(
        latest: true,
        pageSize: latestWindowSize,
        cancelToken: token,
      );
      if (!_accepts(token)) return;
      _merge(page.messages);
      _reconcileCursor = page.latestId ?? _highestId;
      _hasMoreOlder = page.hasMore;
      _invalidateThreads();
    } on Object catch (error) {
      if (!_accepts(token)) return;
      _initialError = error;
    } finally {
      if (_accepts(token)) {
        _initialLoading = false;
        _readTokens.remove(token);
        notifyListeners();
        if (_reconcileQueued) unawaited(reconcile());
      }
    }
  }

  /// Fetches every message after the last id observed through HTTP history.
  ///
  /// Calls coalesce while a fetch is active. A live event arriving during the
  /// fetch schedules exactly one additional pass, closing the event/fetch
  /// race without running concurrent page walks.
  Future<void> reconcile() {
    if (!_active || accountId == null) return Future<void>.value();
    if (isSending || _initialLoading) {
      _reconcileQueued = true;
      return _reconcileFuture ?? Future<void>.value();
    }
    final active = _reconcileFuture;
    if (active != null) {
      _reconcileQueued = true;
      return active;
    }

    _reconcileQueued = false;
    final run = _runReconcile();
    _reconcileFuture = run;
    return run;
  }

  Future<void> _runReconcile() async {
    CancelToken? currentToken;
    try {
      final eligibilityToken = CancelToken();
      currentToken = eligibilityToken;
      _readTokens.add(eligibilityToken);
      final eligibility = await source.eligibility(
        cancelToken: eligibilityToken,
      );
      if (!_accepts(eligibilityToken)) return;
      _readTokens.remove(eligibilityToken);
      currentToken = null;
      _eligibility = eligibility;
      _sendBlock = eligibility.eligible
          ? ChatBlockReason.ok
          : eligibility.reason;
      if (!eligibility.canReadHistory) {
        _delivered.clear();
        _reconcileCursor = 0;
        _hasMoreOlder = false;
        _initialError = null;
        notifyListeners();
        return;
      }

      var cursor = _reconcileCursor;
      while (_active) {
        final token = CancelToken();
        currentToken = token;
        _readTokens.add(token);
        final page = await source.messages(
          afterId: cursor,
          pageSize: deltaPageSize,
          cancelToken: token,
        );
        if (!_accepts(token)) return;
        _readTokens.remove(token);
        currentToken = null;
        _invalidateThreads();
        _initialError = null;

        if (isSending) {
          _deferredPages.add(page);
          _reconcileQueued = true;
        } else {
          _merge(page.messages);
          notifyListeners();
        }

        final next =
            page.latestId ??
            (page.messages.isEmpty ? null : page.messages.last.id);
        if (next == null || next <= cursor) {
          if (page.hasMore) {
            throw StateError(
              'chat delta page did not advance after id $cursor',
            );
          }
        } else {
          cursor = next;
          _reconcileCursor = cursor;
        }
        if (!page.hasMore) break;
        await Future<void>.delayed(Duration.zero);
      }
      _initialError = null;
    } on Object {
      // A failed background read keeps what is already on screen; the next
      // read or live event reconciles it.
    } finally {
      if (currentToken != null) _readTokens.remove(currentToken);
      if (_active) {
        _reconcileFuture = null;
        final repeat = _reconcileQueued && !isSending;
        if (!isSending) _reconcileQueued = false;
        if (repeat) unawaited(reconcile());
      }
    }
  }

  Future<void> loadOlder() async {
    final beforeId = _lowestId;
    if (!_active ||
        accountId == null ||
        beforeId == null ||
        !_hasMoreOlder ||
        _loadingOlder) {
      return;
    }

    _loadingOlder = true;
    notifyListeners();
    final token = CancelToken();
    _readTokens.add(token);
    try {
      final page = await source.messages(
        beforeId: beforeId,
        pageSize: latestWindowSize,
        cancelToken: token,
      );
      if (!_accepts(token)) return;
      _merge(page.messages);
      _hasMoreOlder = page.hasMore;
      _invalidateThreads();
    } on Object {
      // Older pages are optional; the thread stays as it is.
    } finally {
      if (_accepts(token)) {
        _readTokens.remove(token);
        _loadingOlder = false;
        notifyListeners();
      }
    }
  }

  /// Re-reads one message to obtain a fresh signed photo URL after expiration.
  Future<void> refreshMessage(int messageId) async {
    if (!_active || accountId == null || messageId <= 0) return;
    final token = CancelToken();
    _readTokens.add(token);
    try {
      final page = await source.messages(
        afterId: messageId - 1,
        pageSize: 1,
        cancelToken: token,
      );
      if (!_accepts(token)) return;
      _merge(page.messages);
      notifyListeners();
    } on Object {
      // Keep the existing message; the bubble offers "Tap to load again".
    } finally {
      _readTokens.remove(token);
    }
  }

  /// Whether [send] would take this message rather than silently drop it.
  ///
  /// The member can keep writing while earlier messages wait in the outbox.
  bool canAcceptSend(String rawBody) =>
      _active && accountId != null && rawBody.trim().isNotEmpty && canSend;

  /// Inserts or replaces a single delivered message returned by a mutation
  /// (such as answering an evidence offer) so the UI reflects it at once.
  void upsertMessage(ChatMessage message) {
    if (!_active || !source.acceptsMessage(message)) return;
    _delivered[message.id] = message;
    notifyListeners();
  }

  /// Queues a text message in the outbox immediately. The returned future
  /// resolves to `null` once acknowledged or disposed, or to the refusal error.
  Future<Object?> send(String rawBody, {int? dealId}) {
    final body = rawBody.trim();
    if (!canAcceptSend(rawBody)) {
      return Future<Object?>.value(null);
    }
    final pending = _outbox.enqueue(
      conversationKey: conversationKey,
      body: body,
      dealId: dealId,
    );
    return _waitFor(pending.localId);
  }

  /// Queues one message per photo, attaching [caption] to the first one only.
  Future<void> sendPhotos(
    List<XFile> files, {
    String caption = '',
    int? dealId,
  }) async {
    if (!_active || accountId == null || !canSend || files.isEmpty) return;
    final trimmedCaption = caption.trim();
    for (var i = 0; i < files.length; i++) {
      final file = files[i];
      final dims = await readImageDimensions(file.path);
      // Also when the member has left the screen since: they pressed Send.
      _outbox.enqueue(
        conversationKey: conversationKey,
        body: i == 0 ? trimmedCaption : '',
        dealId: dealId,
        sourcePhotoPath: file.path,
        photoWidth: dims.width > 0 ? dims.width : null,
        photoHeight: dims.height > 0 ? dims.height : null,
      );
    }
  }

  /// Retries a refused pending message, keeping its original `localId`.
  Future<Object?> retry(PendingChatMessage failed) {
    if (!_active || accountId == null || !canSend || !failed.hasFailed) {
      return Future<Object?>.value(null);
    }
    final waiter = _waitFor(failed.localId);
    unawaited(_outbox.retry(failed.localId));
    return waiter;
  }

  /// Deletes a pending message from the outbox and removes its local photo.
  Future<void> deletePending(PendingChatMessage message) async {
    if (!_active || accountId == null) return;
    _resolveWaiter(message.localId, null);
    await _outbox.delete(message.localId);
  }

  Future<Object?> _waitFor(String localId) {
    final existing = _sendWaiters[localId];
    if (existing != null) return existing.future;
    final completer = Completer<Object?>();
    _sendWaiters[localId] = completer;
    return completer.future;
  }

  void _resolveWaiter(String localId, Object? result) {
    final completer = _sendWaiters.remove(localId);
    if (completer != null && !completer.isCompleted) {
      completer.complete(result);
    }
  }

  void _onOutboxChanged() {
    if (_active) notifyListeners();
  }

  void _onOutboxOutcome(ChatOutboxOutcome outcome) {
    if (!_active || outcome.conversationKey != conversationKey) return;
    switch (outcome) {
      case ChatOutboxDelivered(:final localId, :final message):
        if (!source.acceptsMessage(message)) {
          _resolveWaiter(
            localId,
            StateError('chat send returned an invalid message identity'),
          );
          return;
        }
        _merge(<ChatMessage>[message]);
        _flushDeferredPages();
        _sendBlock = ChatBlockReason.ok;
        // The ACK may have a higher id than an inbound message not yet fetched.
        _reconcileQueued = true;
        _invalidateThreads();
        _resolveWaiter(localId, null);
        notifyListeners();
        if (!isSending) unawaited(reconcile());
      case ChatOutboxRefused(:final localId, :final error):
        _flushDeferredPages();
        if (error is ApiException && _refusesSending(error)) {
          _sendBlock = error.code == ApiErrorCode.supportChatOff
              ? ChatBlockReason.supportChatOff
              : ChatBlockReason.parse(error.extras['reason']);
          if (_sendBlock == ChatBlockReason.blocked ||
              _sendBlock == ChatBlockReason.supportChatOff) {
            _reconcileQueued = true;
          }
        }
        _resolveWaiter(localId, error);
        notifyListeners();
        if (!isSending && _reconcileQueued) unawaited(reconcile());
    }
  }

  /// A refusal that says the conversation is not sendable: 402 while the
  /// deal is not funded, 403 once one member blocks the other, or 409 when
  /// support chat is switched off.
  static bool _refusesSending(ApiException error) =>
      error.statusCode == 402 ||
      (error.statusCode == 403 && error.extras['reason'] == 'blocked') ||
      (error.statusCode == 409 && error.code == ApiErrorCode.supportChatOff);

  void _flushDeferredPages() {
    for (final page in _deferredPages) {
      _merge(page.messages);
    }
    _deferredPages.clear();
  }

  void _merge(Iterable<ChatMessage> incoming) {
    final echoedClientIds = <String>[];
    for (final message in incoming) {
      if (source.acceptsMessage(message)) {
        _delivered[message.id] = message;
        if (source.isOwnMessage(message, accountId) &&
            message.clientMessageId != null) {
          echoedClientIds.add(message.clientMessageId!);
          _resolveWaiter(message.clientMessageId!, null);
        }
      }
    }
    if (echoedClientIds.isNotEmpty) {
      _outbox.acknowledgeClientIds(conversationKey, echoedClientIds);
    }
  }

  bool _accepts(CancelToken token) =>
      _active && !token.isCancelled && _readTokens.contains(token);

  void _onLiveChanged() {
    if (_active) unawaited(reconcile());
  }

  @override
  void dispose() {
    if (!_active) return;
    _active = false;
    _unsubscribeLive?.call();
    _outcomeSub?.cancel();
    _outbox.removeListener(_onOutboxChanged);
    for (final token in _readTokens) {
      token.cancel('chat controller disposed');
    }
    _readTokens.clear();
    _deferredPages.clear();
    for (final waiter in _sendWaiters.values) {
      if (!waiter.isCompleted) waiter.complete(null);
    }
    _sendWaiters.clear();
    super.dispose();
  }
}
