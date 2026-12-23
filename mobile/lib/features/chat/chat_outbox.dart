/// Per-account persistent outbox for chat messages and photos.
///
/// Messages are written to disk (atomic JSON index + prepared photo files in
/// the account's folder inside the app support directory) before the first send
/// attempt, sent oldest-first per conversation, retried automatically on
/// transient failures (offline, timeout, 5xx, 429), and wiped on sign-out.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart'
    show AppLifecycleState, WidgetsBinding, WidgetsBindingObserver;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/legacy.dart' show ChangeNotifierProvider;
import 'package:path_provider/path_provider.dart';

import '../../app/app_state.dart';
import '../../core/api/api_exception.dart';
import '../../core/api/error_codes.dart';
import '../../core/live/live_updates.dart';
import '../../core/media/photo_prepare.dart'
    show deleteQuietly, extensionFor, readHead, sniffImageType;
import '../../core/session/session.dart';
import '../../data/repositories.dart';
import '../../domain/chat.dart';
import 'chat_source.dart';

typedef ChatOutboxSender =
    Future<ChatMessage> Function({
      required String conversationKey,
      required String body,
      String? photoPath,
      String? photoFileName,
      required String clientMessageId,
      int? dealId,
      CancelToken? cancelToken,
    });

sealed class ChatOutboxOutcome {
  const ChatOutboxOutcome(this.conversationKey, this.localId);

  final String conversationKey;
  final String localId;
}

class ChatOutboxDelivered extends ChatOutboxOutcome {
  const ChatOutboxDelivered(super.conversationKey, super.localId, this.message);

  final ChatMessage message;
}

class ChatOutboxRefused extends ChatOutboxOutcome {
  const ChatOutboxRefused(super.conversationKey, super.localId, this.error);

  final Object? error;
}

/// Persists one account's pending chat entries and photo files.
abstract interface class ChatOutboxStore {
  Future<List<PendingChatMessage>> load(int accountId);
  Future<void> save(int accountId, List<PendingChatMessage> entries);

  /// Copies [sourcePath] into the account folder and returns the stored file
  /// name and resolved path.
  Future<({String fileName, String path})> storePhoto({
    required int accountId,
    required String localId,
    required String sourcePath,
  });

  Future<String?> resolvePhotoPath(int accountId, String fileName);
  Future<bool> photoExists(int accountId, String fileName);
  Future<void> deletePhoto(int accountId, String fileName);
  Future<void> deleteAccount(int accountId);
}

/// Rejects filenames containing path separators or traversal segments.
bool _isSafeFileName(String name) =>
    name.isNotEmpty &&
    !name.contains('/') &&
    !name.contains('\\') &&
    !name.contains('..');

class FileChatOutboxStore implements ChatOutboxStore {
  FileChatOutboxStore({Future<Directory> Function()? baseDirectory})
    : _baseDirectory = baseDirectory ?? getApplicationSupportDirectory;

  final Future<Directory> Function() _baseDirectory;

  Future<Directory> _accountDir(int accountId, {bool create = false}) async {
    final base = await _baseDirectory();
    final dir = Directory(
      '${base.path}${Platform.pathSeparator}chat_outbox'
      '${Platform.pathSeparator}$accountId',
    );
    if (create && !await dir.exists()) {
      await dir.create(recursive: true);
    }
    return dir;
  }

  File _indexFile(Directory dir) =>
      File('${dir.path}${Platform.pathSeparator}index.json');

  File _tempIndexFile(Directory dir) =>
      File('${dir.path}${Platform.pathSeparator}index.json.tmp');

  @override
  Future<List<PendingChatMessage>> load(int accountId) async {
    final dir = await _accountDir(accountId);
    if (!await dir.exists()) return const [];
    final file = _indexFile(dir);
    if (!await file.exists()) return const [];
    try {
      final raw = await file.readAsString();
      final decoded = jsonDecode(raw);
      if (decoded is! List) throw const FormatException('not a list');
      final entries = <PendingChatMessage>[];
      for (final item in decoded) {
        if (item is! Map) throw const FormatException('entry not a map');
        final entry = _decodeEntry(Map<String, dynamic>.from(item), dir);
        if (entry != null) entries.add(entry);
      }
      return entries;
    } on Object {
      // Discard a corrupt index rather than crashing the member's session.
      await deleteQuietly(file.path);
      return const [];
    }
  }

  PendingChatMessage? _decodeEntry(Map<String, dynamic> json, Directory dir) {
    final conversationKey = json['conversation_key'];
    final localId = json['local_id'];
    final body = json['body'];
    final createdAtRaw = json['created_at'];
    final stateRaw = json['state'];
    if (conversationKey is! String ||
        conversationKey.isEmpty ||
        localId is! String ||
        localId.isEmpty ||
        body is! String ||
        createdAtRaw is! String) {
      throw const FormatException('missing required field');
    }
    final createdAt = DateTime.tryParse(createdAtRaw);
    if (createdAt == null) throw const FormatException('invalid created_at');
    final photoFileName = json['photo_file_name'];
    if (photoFileName != null &&
        (photoFileName is! String || !_isSafeFileName(photoFileName))) {
      return null;
    }
    final photoWidth = json['photo_width'];
    final photoHeight = json['photo_height'];
    final rawDealId = json['deal_id'];
    final dealId = rawDealId is int && rawDealId > 0 ? rawDealId : null;
    final state = stateRaw == 'refused'
        ? PendingMessageState.refused
        : PendingMessageState.waiting;
    return PendingChatMessage(
      conversationKey: conversationKey,
      localId: localId,
      body: body,
      dealId: dealId,
      photoFileName: photoFileName as String?,
      photoPath: photoFileName == null
          ? null
          : '${dir.path}${Platform.pathSeparator}$photoFileName',
      photoWidth: photoWidth is int ? photoWidth : null,
      photoHeight: photoHeight is int ? photoHeight : null,
      createdAt: createdAt.toLocal(),
      state: state,
    );
  }

  @override
  Future<void> save(int accountId, List<PendingChatMessage> entries) async {
    final dir = await _accountDir(accountId, create: entries.isNotEmpty);
    if (!await dir.exists()) return;
    final payload = [
      for (final entry in entries)
        {
          'conversation_key': entry.conversationKey,
          'local_id': entry.localId,
          'body': entry.body,
          if (entry.dealId != null) 'deal_id': entry.dealId,
          'photo_file_name': entry.photoFileName,
          'photo_width': entry.photoWidth,
          'photo_height': entry.photoHeight,
          'created_at': entry.createdAt.toUtc().toIso8601String(),
          'state': entry.state == PendingMessageState.refused
              ? 'refused'
              : 'waiting',
        },
    ];
    final tmp = _tempIndexFile(dir);
    final target = _indexFile(dir);
    await tmp.writeAsString(jsonEncode(payload), flush: true);
    await tmp.rename(target.path);
  }

  @override
  Future<({String fileName, String path})> storePhoto({
    required int accountId,
    required String localId,
    required String sourcePath,
  }) async {
    final dir = await _accountDir(accountId, create: true);
    final contentType =
        sniffImageType(await readHead(sourcePath)) ?? 'image/jpeg';
    final fileName = '$localId.${extensionFor(contentType)}';
    final targetPath = '${dir.path}${Platform.pathSeparator}$fileName';
    await File(sourcePath).copy(targetPath);
    return (fileName: fileName, path: targetPath);
  }

  @override
  Future<String?> resolvePhotoPath(int accountId, String fileName) async {
    if (!_isSafeFileName(fileName)) return null;
    final dir = await _accountDir(accountId);
    return '${dir.path}${Platform.pathSeparator}$fileName';
  }

  @override
  Future<bool> photoExists(int accountId, String fileName) async {
    final path = await resolvePhotoPath(accountId, fileName);
    if (path == null) return false;
    return File(path).exists();
  }

  @override
  Future<void> deletePhoto(int accountId, String fileName) async {
    final path = await resolvePhotoPath(accountId, fileName);
    if (path != null) await deleteQuietly(path);
  }

  @override
  Future<void> deleteAccount(int accountId) async {
    final dir = await _accountDir(accountId);
    if (!await dir.exists()) return;
    try {
      await dir.delete(recursive: true);
    } on FileSystemException {
      // Already removed or locked by the OS.
    }
  }
}

final chatOutboxStoreProvider = Provider<ChatOutboxStore>(
  (ref) => FileChatOutboxStore(),
);

final chatOutboxProvider = ChangeNotifierProvider<ChatOutbox>((ref) {
  final accountId = ref.watch(
    sessionProvider.select(
      (session) => session is SessionSignedIn ? session.account.id : null,
    ),
  );
  final chatRepo = ref.watch(chatRepositoryProvider);
  final supportRepo = ref.watch(supportRepositoryProvider);
  final live = ref.read(liveUpdatesProvider);
  ChatSource sourceFor(String conversationKey) {
    if (conversationKey == SupportChatSource.key) {
      return SupportChatSource(repository: supportRepo);
    }
    final matchId = MatchChatSource.parseMatchId(conversationKey);
    if (matchId == null) {
      throw StateError('unsupported conversation: $conversationKey');
    }
    return MatchChatSource(matchId: matchId, repository: chatRepo);
  }

  final outbox = ChatOutbox(
    accountId: accountId,
    store: ref.watch(chatOutboxStoreProvider),
    sender:
        ({
          required conversationKey,
          required body,
          photoPath,
          photoFileName,
          required clientMessageId,
          dealId,
          cancelToken,
        }) => sourceFor(conversationKey).send(
          body: body,
          photoPath: photoPath,
          photoFileName: photoFileName,
          clientMessageId: clientMessageId,
          dealId: dealId,
          cancelToken: cancelToken,
        ),
    onDelivered: (delivered) {
      if (!ref.mounted) return;
      if (delivered.conversationKey == SupportChatSource.key) {
        ref
          ..invalidate(supportChatProvider)
          ..invalidate(unreadNotificationsProvider);
      } else {
        ref
          ..invalidate(chatThreadsProvider)
          ..invalidate(unreadNotificationsProvider);
      }
    },
    observeLifecycle: true,
  );
  final unsubscribeReconnect = live.registerReconnect(outbox.triggerRetry);
  ref.onDispose(() {
    unsubscribeReconnect();
    outbox.dispose();
  });
  return outbox;
});

/// Owns the queued messages of one account and drives sequential delivery per
/// conversation across screen closes and app restarts.
class ChatOutbox extends ChangeNotifier with WidgetsBindingObserver {
  ChatOutbox({
    required this.accountId,
    required ChatOutboxStore store,
    required ChatOutboxSender sender,
    void Function(ChatOutboxDelivered delivered)? onDelivered,
    Duration initialBackoff = const Duration(seconds: 5),
    Duration maxBackoff = const Duration(minutes: 2),
    bool observeLifecycle = false,
  }) : _store = store,
       _sender = sender,
       _onDelivered = onDelivered,
       _initialBackoff = initialBackoff,
       _maxBackoff = maxBackoff,
       _observeLifecycle = observeLifecycle {
    if (_observeLifecycle) {
      WidgetsBinding.instance.addObserver(this);
    }
    ready = _queueWrite(_loadInitial);
  }

  final int? accountId;
  final ChatOutboxStore _store;
  final ChatOutboxSender _sender;
  final void Function(ChatOutboxDelivered delivered)? _onDelivered;
  final Duration _initialBackoff;
  final Duration _maxBackoff;
  final bool _observeLifecycle;

  late final Future<void> ready;
  final List<PendingChatMessage> _entries = [];
  final Set<String> _inFlightConversations = {};
  final Set<String> _scheduledConversations = {};
  final Map<String, CancelToken> _cancelTokens = {};
  final StreamController<ChatOutboxOutcome> _outcomes =
      StreamController<ChatOutboxOutcome>.broadcast();

  Future<void> _writeChain = Future<void>.value();
  Timer? _retryTimer;
  int _retryAttempts = 0;
  bool _stopped = false;
  bool _disposed = false;

  Stream<ChatOutboxOutcome> get outcomes => _outcomes.stream;

  bool get isStopped => _stopped;

  List<PendingChatMessage> pendingFor(String conversationKey) => [
    for (final entry in _entries)
      if (entry.conversationKey == conversationKey) entry,
  ];

  List<PendingChatMessage> get allEntries =>
      List<PendingChatMessage>.unmodifiable(_entries);

  bool hasInFlight(String conversationKey) =>
      _inFlightConversations.contains(conversationKey) ||
      _scheduledConversations.contains(conversationKey);

  bool hasOfflineWaiting(String conversationKey) => _entries.any(
    (entry) =>
        entry.conversationKey == conversationKey &&
        entry.state == PendingMessageState.waiting &&
        entry.offline,
  );

  bool get hasWaiting =>
      _entries.any((entry) => entry.state == PendingMessageState.waiting);

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      triggerRetry();
    }
  }

  Future<void> _loadInitial() async {
    final id = accountId;
    if (id == null || _stopped) return;
    final loaded = await _store.load(id);
    if (_stopped || _disposed) return;
    if (loaded.isNotEmpty) {
      // Before anything written while the queue was being read.
      _entries.insertAll(0, loaded);
      notifyListeners();
      _pumpAll();
    }
  }

  /// Adds a message to memory immediately, persists it (plus any photo file)
  /// before the first send attempt, and kicks off sequential delivery.
  PendingChatMessage enqueue({
    required String conversationKey,
    required String body,
    int? dealId,
    String? sourcePhotoPath,
    int? photoWidth,
    int? photoHeight,
  }) {
    final id = accountId;
    final entryId = newChatClientId();
    final pending = PendingChatMessage(
      conversationKey: conversationKey,
      localId: entryId,
      body: body,
      dealId: dealId,
      photoPath: sourcePhotoPath,
      photoWidth: photoWidth,
      photoHeight: photoHeight,
      createdAt: DateTime.now(),
    );
    if (_stopped || _disposed || id == null) return pending;

    _entries.add(pending);
    _scheduledConversations.add(conversationKey);
    notifyListeners();

    _queueWrite(() async {
      if (_stopped) return;
      String? fileName;
      String? storedPath;
      if (sourcePhotoPath != null) {
        try {
          final stored = await _store.storePhoto(
            accountId: id,
            localId: entryId,
            sourcePath: sourcePhotoPath,
          );
          if (_stopped) {
            await _store.deletePhoto(id, stored.fileName);
            return;
          }
          fileName = stored.fileName;
          storedPath = stored.path;
        } on Object catch (error) {
          if (_stopped) return;
          _markRefusedInMemory(entryId, error);
          await _store.save(id, _entries);
          if (!_disposed && !_outcomes.isClosed) {
            _outcomes.add(ChatOutboxRefused(conversationKey, entryId, error));
          }
          notifyListeners();
          return;
        }
        final idx = _entries.indexWhere((e) => e.localId == entryId);
        if (idx >= 0) {
          _entries[idx] = PendingChatMessage(
            conversationKey: _entries[idx].conversationKey,
            localId: entryId,
            body: _entries[idx].body,
            dealId: _entries[idx].dealId,
            photoFileName: fileName,
            photoPath: storedPath,
            photoWidth: _entries[idx].photoWidth,
            photoHeight: _entries[idx].photoHeight,
            createdAt: _entries[idx].createdAt,
            state: _entries[idx].state,
            offline: _entries[idx].offline,
            lastError: _entries[idx].lastError,
          );
          notifyListeners();
        }
        // The outbox owns the photo now; the picker's copy goes.
        if (storedPath != sourcePhotoPath) await deleteQuietly(sourcePhotoPath);
      }
      if (_stopped) return;
      await _store.save(id, _entries);
    }).whenComplete(() {
      _scheduledConversations.remove(conversationKey);
      if (!_stopped && !_disposed) _pump(conversationKey);
    }).ignore();

    return pending;
  }

  /// Retries a refused entry, keeping its original `localId`.
  Future<void> retry(String localId) async {
    final id = accountId;
    if (_stopped || _disposed || id == null) return;
    final idx = _entries.indexWhere((e) => e.localId == localId);
    if (idx < 0) return;
    final entry = _entries[idx];
    if (entry.state != PendingMessageState.refused) return;
    _entries[idx] = entry.retrying();
    _retryAttempts = 0;
    notifyListeners();
    await _queueWrite(() async {
      if (_stopped) return;
      await _store.save(id, _entries);
    });
    _pump(entry.conversationKey);
  }

  /// Removes a pending entry from the queue and deletes its stored photo.
  Future<void> delete(String localId) async {
    final id = accountId;
    if (_stopped || _disposed || id == null) return;
    final idx = _entries.indexWhere((e) => e.localId == localId);
    if (idx < 0) return;
    final removed = _entries.removeAt(idx);
    final token = _cancelTokens.remove(localId);
    token?.cancel('pending message deleted');
    notifyListeners();
    await _queueWrite(() async {
      if (_stopped) return;
      if (removed.photoFileName != null) {
        await _store.deletePhoto(id, removed.photoFileName!);
      }
      await _store.save(id, _entries);
    });
  }

  /// Drops any pending entries whose `client_message_id` already appeared in
  /// the server history.
  void acknowledgeClientIds(
    String conversationKey,
    Iterable<String> clientIds,
  ) {
    final id = accountId;
    if (_stopped || _disposed || id == null) return;
    final known = clientIds.toSet();
    if (known.isEmpty) return;
    final removed = <PendingChatMessage>[];
    _entries.removeWhere((entry) {
      if (entry.conversationKey == conversationKey &&
          known.contains(entry.localId)) {
        removed.add(entry);
        return true;
      }
      return false;
    });
    if (removed.isEmpty) return;
    notifyListeners();
    _queueWrite(() async {
      if (_stopped) return;
      for (final entry in removed) {
        if (entry.photoFileName != null) {
          await _store.deletePhoto(id, entry.photoFileName!);
        }
      }
      await _store.save(id, _entries);
    }).ignore();
  }

  /// Immediately retries all conversations with waiting entries (socket
  /// reconnect, app resumed).
  void triggerRetry() {
    if (_stopped || _disposed || accountId == null) return;
    _retryTimer?.cancel();
    _retryTimer = null;
    _retryAttempts = 0;
    _pumpAll();
  }

  /// Stops sending immediately and deletes this account's outbox folder.
  Future<void> clearOnSignOut() async {
    final id = accountId;
    if (_stopped) return;
    _stopped = true;
    _retryTimer?.cancel();
    _retryTimer = null;
    for (final token in _cancelTokens.values.toList(growable: false)) {
      token.cancel('signed out');
    }
    _cancelTokens.clear();
    _inFlightConversations.clear();
    _scheduledConversations.clear();
    _entries.clear();
    if (!_disposed) notifyListeners();
    if (id == null) return;
    await _queueWrite(() => _store.deleteAccount(id));
  }

  void _pumpAll() {
    final conversations = <String>{
      for (final entry in _entries)
        if (entry.state == PendingMessageState.waiting) entry.conversationKey,
    };
    for (final conversation in conversations) {
      _pump(conversation);
    }
  }

  void _pump(String conversationKey) {
    if (_stopped || _disposed || accountId == null) return;
    if (_inFlightConversations.contains(conversationKey)) return;
    final next = _nextWaiting(conversationKey);
    if (next == null) return;
    unawaited(_drain(conversationKey));
  }

  /// The queue is in the order the member wrote it, across restarts too.
  PendingChatMessage? _nextWaiting(String conversationKey) => _entries
      .where(
        (entry) =>
            entry.conversationKey == conversationKey &&
            entry.state == PendingMessageState.waiting,
      )
      .firstOrNull;

  Future<void> _drain(String conversationKey) async {
    final id = accountId;
    if (id == null || _stopped || _disposed) return;
    _inFlightConversations.add(conversationKey);
    try {
      await ready;
      while (!_stopped && !_disposed) {
        await _writeChain;
        if (_stopped || _disposed) return;
        final next = _nextWaiting(conversationKey);
        if (next == null) return;

        // Validate photo file before sending; a missing file marks only this
        // entry refused so subsequent messages keep going.
        String? photoPath;
        if (next.photoFileName != null) {
          final exists = await _store.photoExists(id, next.photoFileName!);
          if (_stopped || _disposed) return;
          if (!exists) {
            final err = FileSystemException(
              'chat photo missing',
              next.photoFileName,
            );
            _markRefusedInMemory(next.localId, err);
            await _queueWrite(() async {
              if (_stopped) return;
              await _store.save(id, _entries);
            });
            if (!_outcomes.isClosed) {
              _outcomes.add(
                ChatOutboxRefused(conversationKey, next.localId, err),
              );
            }
            notifyListeners();
            continue;
          }
          photoPath = await _store.resolvePhotoPath(id, next.photoFileName!);
        }

        final token = CancelToken();
        _cancelTokens[next.localId] = token;
        try {
          final message = await _sender(
            conversationKey: conversationKey,
            body: next.body,
            photoPath: photoPath,
            photoFileName: next.photoFileName,
            clientMessageId: next.localId,
            dealId: next.dealId,
            cancelToken: token,
          );
          _cancelTokens.remove(next.localId);
          if (_stopped || _disposed) return;
          if (token.isCancelled) continue; // deleted while being sent

          _retryAttempts = 0;
          _retryTimer?.cancel();
          _retryTimer = null;

          final removed = _removeInMemory(next.localId);
          // Clear in-flight state before notifying listeners when no more
          // messages wait so reconcile runs right away.
          if (_nextWaiting(conversationKey) == null) {
            _inFlightConversations.remove(conversationKey);
          }
          await _queueWrite(() async {
            if (_stopped) return;
            if (removed?.photoFileName != null) {
              await _store.deletePhoto(id, removed!.photoFileName!);
            }
            await _store.save(id, _entries);
          });
          final delivered = ChatOutboxDelivered(
            conversationKey,
            next.localId,
            message,
          );
          _onDelivered?.call(delivered);
          if (!_outcomes.isClosed) _outcomes.add(delivered);
          notifyListeners();
          // Re-check in case another message was queued while saving.
          if (_nextWaiting(conversationKey) != null) {
            _inFlightConversations.add(conversationKey);
          } else {
            return;
          }
        } on Object catch (error) {
          _cancelTokens.remove(next.localId);
          if (_stopped || _disposed) return;
          if (token.isCancelled) continue; // deleted while being sent

          final retryable = _isRetryable(error);
          if (retryable) {
            final offline = _isOfflineError(error);
            final idx = _entries.indexWhere((e) => e.localId == next.localId);
            if (idx >= 0) {
              _entries[idx] = _entries[idx].waiting(offline: offline);
            }
            notifyListeners();
            _scheduleRetry();
            return;
          }

          _markRefusedInMemory(next.localId, error);
          await _queueWrite(() async {
            if (_stopped) return;
            await _store.save(id, _entries);
          });
          if (!_outcomes.isClosed) {
            _outcomes.add(
              ChatOutboxRefused(conversationKey, next.localId, error),
            );
          }
          notifyListeners();
        }
      }
    } finally {
      _inFlightConversations.remove(conversationKey);
    }
  }

  void _scheduleRetry() {
    if (_stopped || _disposed || _retryTimer != null) return;
    final factor = 1 << _retryAttempts.clamp(0, 6);
    final rawMs = _initialBackoff.inMilliseconds * factor;
    final delayMs = rawMs.clamp(0, _maxBackoff.inMilliseconds);
    _retryAttempts++;
    _retryTimer = Timer(Duration(milliseconds: delayMs), () {
      _retryTimer = null;
      _pumpAll();
    });
  }

  PendingChatMessage? _removeInMemory(String localId) {
    final idx = _entries.indexWhere((e) => e.localId == localId);
    if (idx < 0) return null;
    return _entries.removeAt(idx);
  }

  void _markRefusedInMemory(String localId, Object? error) {
    final idx = _entries.indexWhere((e) => e.localId == localId);
    if (idx >= 0) {
      _entries[idx] = _entries[idx].failed(error);
    }
  }

  /// Runs [task] after every write queued before it. Never throws: with a full
  /// disk a message is still sent from memory, it only won't survive a restart.
  Future<void> _queueWrite(Future<void> Function() task) =>
      _writeChain = _writeChain.then((_) async {
        try {
          await task();
        } on Object catch (_) {
          // The message stays in memory; the app logs nothing.
        }
      });

  static bool _isRetryable(Object error) {
    if (error is ApiException) {
      if (error.code == ApiErrorCode.supportPhotoUnavailable) return false;
      if (error.kind == ApiFailureKind.offline ||
          error.kind == ApiFailureKind.timeout ||
          error.kind == ApiFailureKind.rateLimited ||
          error.kind == ApiFailureKind.server ||
          error.kind == ApiFailureKind.cancelled) {
        return true;
      }
      final status = error.statusCode;
      if (status != null && (status == 429 || status >= 500)) return true;
      return false;
    }
    return error is SocketException || error is TimeoutException;
  }

  static bool _isOfflineError(Object error) =>
      (error is ApiException && error.kind == ApiFailureKind.offline) ||
      error is SocketException;

  @override
  void dispose() {
    if (_disposed) return;
    _disposed = true;
    _stopped = true;
    if (_observeLifecycle) {
      WidgetsBinding.instance.removeObserver(this);
    }
    _retryTimer?.cancel();
    _retryTimer = null;
    for (final token in _cancelTokens.values.toList(growable: false)) {
      token.cancel('outbox disposed');
    }
    _cancelTokens.clear();
    unawaited(_outcomes.close());
    super.dispose();
  }
}

/// Generates a random UUID v4 used as `client_message_id`.
String newChatClientId() {
  final random = Random.secure();
  final bytes = List<int>.generate(16, (_) => random.nextInt(256));
  bytes[6] = (bytes[6] & 0x0f) | 0x40;
  bytes[8] = (bytes[8] & 0x3f) | 0x80;
  final hex = bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
  return '${hex.substring(0, 8)}-${hex.substring(8, 12)}-${hex.substring(12, 16)}-${hex.substring(16, 20)}-${hex.substring(20)}';
}
