import '../models/chat.dart';
import 'api_client.dart';

/// Customer <-> shop chat (/api/chats). Tests swap in a fake implementation.
abstract class ChatApi {
  /// Newest first, with the total unread count.
  Future<(List<Conversation>, int)> conversations();
  Future<int> unread();

  /// Opens the chat with a shop (customers), sending [body] when given.
  Future<(Conversation, ChatMessage?)> open(int garageId, {String? body, int? productId});

  /// The newest page, older ones with [before], or only newer than [after]
  /// (polling). Marks the chat as read.
  Future<ChatPage> messages(int conversationId, {int? after, int? before});
  Future<ChatMessage> send(int conversationId, String body, {int? productId});
}

class HttpChatApi implements ChatApi {
  HttpChatApi(this._client);

  final ApiClient _client;

  @override
  Future<(List<Conversation>, int)> conversations() async {
    final data = await _client.get('/chats');
    return (
      (data['conversations'] as List? ?? const [])
          .map((c) => Conversation.fromJson(c as Map<String, dynamic>))
          .toList(),
      (data['unread'] as num?)?.toInt() ?? 0,
    );
  }

  @override
  Future<int> unread() async => ((await _client.get('/chats/unread'))['unread'] as num?)?.toInt() ?? 0;

  @override
  Future<(Conversation, ChatMessage?)> open(int garageId, {String? body, int? productId}) async {
    final data = await _client.post('/chats', {
      'garage_id': garageId,
      'body': ?body,
      'product_id': ?productId,
    });
    final message = data['message'];
    return (
      Conversation.fromJson(data['conversation'] as Map<String, dynamic>),
      message == null ? null : ChatMessage.fromJson(message as Map<String, dynamic>),
    );
  }

  @override
  Future<ChatPage> messages(int conversationId, {int? after, int? before}) async => ChatPage.fromJson(
    await _client.get('/chats/$conversationId/messages', query: {
      'after': after == null ? '' : '$after',
      'before': before == null ? '' : '$before',
    }),
  );

  @override
  Future<ChatMessage> send(int conversationId, String body, {int? productId}) async {
    final data = await _client.post('/chats/$conversationId/messages', {'body': body, 'product_id': ?productId});
    return ChatMessage.fromJson(data['message'] as Map<String, dynamic>);
  }
}
