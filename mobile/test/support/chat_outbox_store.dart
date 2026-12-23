/// An outbox store that keeps everything in memory.
library;

import 'dart:io';

import 'package:shiptrip/domain/chat.dart';
import 'package:shiptrip/features/chat/chat_outbox.dart';
import 'package:shiptrip/features/chat/chat_source.dart';

class MemoryChatOutboxStore implements ChatOutboxStore {
  final Map<int, List<PendingChatMessage>> _entries = {};
  final Map<String, String> _photos = {};

  @override
  Future<List<PendingChatMessage>> load(int accountId) async =>
      List<PendingChatMessage>.from(_entries[accountId] ?? const []);

  @override
  Future<void> save(int accountId, List<PendingChatMessage> entries) async {
    _entries[accountId] = List<PendingChatMessage>.from(entries);
  }

  @override
  Future<({String fileName, String path})> storePhoto({
    required int accountId,
    required String localId,
    required String sourcePath,
  }) async {
    final fileName = '$localId.jpg';
    _photos['$accountId/$fileName'] = sourcePath;
    return (fileName: fileName, path: sourcePath);
  }

  @override
  Future<String?> resolvePhotoPath(int accountId, String fileName) async =>
      _photos['$accountId/$fileName'];

  @override
  Future<bool> photoExists(int accountId, String fileName) async {
    final path = _photos['$accountId/$fileName'];
    return path != null && File(path).existsSync();
  }

  @override
  Future<void> deletePhoto(int accountId, String fileName) async {
    _photos.remove('$accountId/$fileName');
  }

  @override
  Future<void> deleteAccount(int accountId) async {
    _entries.remove(accountId);
    _photos.removeWhere((key, _) => key.startsWith('$accountId/'));
  }
}

/// An outbox of account 42 that sends straight through [source].
ChatOutbox outboxOver(
  ChatSource source, {
  Duration initialBackoff = const Duration(seconds: 5),
}) => ChatOutbox(
  accountId: 42,
  store: MemoryChatOutboxStore(),
  initialBackoff: initialBackoff,
  sender:
      ({
        required conversationKey,
        required body,
        photoPath,
        photoFileName,
        required clientMessageId,
        dealId,
        cancelToken,
      }) => source.send(
        body: body,
        photoPath: photoPath,
        photoFileName: photoFileName,
        clientMessageId: clientMessageId,
        dealId: dealId,
        cancelToken: cancelToken,
      ),
);
