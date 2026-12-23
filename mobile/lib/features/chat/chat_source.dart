/// Conversation transport interface for [ChatThreadController].
///
/// Match-only actions (block, unblock, report) stay outside this contract so
/// the controller and UI can serve other conversations such as support chat.
library;

import 'package:dio/dio.dart';

import '../../data/repositories.dart';
import '../../domain/chat.dart';
import '../../domain/support.dart';

abstract interface class ChatSource {
  String get conversationKey;

  Future<ChatEligibility> eligibility({CancelToken? cancelToken});

  Future<ChatMessagePage> messages({
    int page = 1,
    int pageSize = 50,
    bool latest = false,
    int? afterId,
    int? beforeId,
    CancelToken? cancelToken,
  });

  Future<ChatMessage> send({
    required String body,
    String? photoPath,
    String? photoFileName,
    String? clientMessageId,
    int? dealId,
    CancelToken? cancelToken,
  });

  /// Whether a message returned by history or send belongs to this thread.
  bool acceptsMessage(ChatMessage message);

  /// Whether [message] was written by the signed-in member.
  bool isOwnMessage(ChatMessage message, int? accountId);
}

class MatchChatSource implements ChatSource {
  const MatchChatSource({
    required this.matchId,
    required ChatRepository repository,
  }) : _repository = repository;

  static String keyFor(int matchId) => 'match:$matchId';

  static int? parseMatchId(String conversationKey) {
    if (!conversationKey.startsWith('match:')) return null;
    final id = int.tryParse(conversationKey.substring('match:'.length));
    return id != null && id > 0 ? id : null;
  }

  final int matchId;
  final ChatRepository _repository;

  @override
  String get conversationKey => keyFor(matchId);

  @override
  Future<ChatEligibility> eligibility({CancelToken? cancelToken}) =>
      _repository.eligibility(matchId: matchId, cancelToken: cancelToken);

  @override
  Future<ChatMessagePage> messages({
    int page = 1,
    int pageSize = 50,
    bool latest = false,
    int? afterId,
    int? beforeId,
    CancelToken? cancelToken,
  }) => _repository.messages(
    matchId: matchId,
    page: page,
    pageSize: pageSize,
    latest: latest,
    afterId: afterId,
    beforeId: beforeId,
    cancelToken: cancelToken,
  );

  @override
  Future<ChatMessage> send({
    required String body,
    String? photoPath,
    String? photoFileName,
    String? clientMessageId,
    int? dealId,
    CancelToken? cancelToken,
  }) => _repository.send(
    matchId: matchId,
    body: body,
    photoPath: photoPath,
    photoFileName: photoFileName,
    clientMessageId: clientMessageId,
    cancelToken: cancelToken,
  );

  @override
  bool acceptsMessage(ChatMessage message) =>
      message.id > 0 && message.matchId == matchId;

  @override
  bool isOwnMessage(ChatMessage message, int? accountId) =>
      accountId != null && message.senderId == accountId;
}

/// Transport for the single Wassla Support conversation (`conversationKey: "support"`).
///
/// Keeps the latest server-supplied thread state, reply promise and delivery
/// cards seen on summary and history pages so [SupportChatScreen] renders them
/// without issuing duplicate reads.
class SupportChatSource implements ChatSource {
  SupportChatSource({required SupportRepository repository})
    : _repository = repository;

  static const String key = 'support';

  final SupportRepository _repository;

  SupportThreadState _state = SupportThreadState.none;
  SupportReplyPromise _reply = SupportReplyPromise.today;
  bool _isOpen = true;
  DateTime? _opensAt;
  List<SupportDealCard> _summaryDeals = const [];
  final Map<int, SupportDealCard> _dealsById = {};

  SupportThreadState get state => _state;
  SupportReplyPromise get reply => _reply;
  bool get isOpen => _isOpen;
  DateTime? get opensAt => _opensAt;
  List<SupportDealCard> get summaryDeals => _summaryDeals;
  Map<int, SupportDealCard> get dealsById => Map.unmodifiable(_dealsById);

  SupportDealCard? dealById(int? id) => id == null ? null : _dealsById[id];

  @override
  String get conversationKey => key;

  @override
  Future<ChatEligibility> eligibility({CancelToken? cancelToken}) async {
    final summary = await _repository.chat(cancelToken: cancelToken);
    _state = summary.state;
    _reply = summary.reply;
    _isOpen = summary.isOpen;
    _opensAt = summary.opensAt;
    _summaryDeals = summary.deals;
    for (final card in summary.deals) {
      if (card.id > 0) _dealsById[card.id] = card;
    }
    return ChatEligibility(
      eligible: summary.enabled,
      reason: summary.enabled
          ? ChatBlockReason.ok
          : ChatBlockReason.supportChatOff,
      matchId: 0,
    );
  }

  @override
  Future<ChatMessagePage> messages({
    int page = 1,
    int pageSize = 50,
    bool latest = false,
    int? afterId,
    int? beforeId,
    CancelToken? cancelToken,
  }) async {
    final result = await _repository.messages(
      page: page,
      pageSize: pageSize,
      latest: latest,
      afterId: afterId,
      beforeId: beforeId,
      cancelToken: cancelToken,
    );
    if (result.support case final meta?) {
      if (beforeId == null) {
        _state = meta.state;
        _reply = meta.reply;
        _isOpen = meta.isOpen;
        _opensAt = meta.opensAt;
      }
      _dealsById.addAll(meta.deals);
    }
    return result;
  }

  @override
  Future<ChatMessage> send({
    required String body,
    String? photoPath,
    String? photoFileName,
    String? clientMessageId,
    int? dealId,
    CancelToken? cancelToken,
  }) => _repository.send(
    body: body,
    photoPath: photoPath,
    photoFileName: photoFileName,
    clientMessageId: clientMessageId,
    dealId: dealId,
    cancelToken: cancelToken,
  );

  @override
  bool acceptsMessage(ChatMessage message) => message.id > 0;

  @override
  bool isOwnMessage(ChatMessage message, int? accountId) => !message.fromStaff;
}
