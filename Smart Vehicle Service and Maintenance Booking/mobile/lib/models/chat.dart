import 'product.dart';

DateTime? _time(Object? v) => v == null ? null : DateTime.tryParse(v.toString())?.toLocal();

/// A product attached to a message ("Is this available?").
class ChatProduct {
  const ChatProduct({required this.id, required this.name, this.finalPrice, this.photoUrl, this.available = true});

  final int id;
  final String name;
  final double? finalPrice;
  final String? photoUrl;

  /// Still listed in the shop (it may have been removed since).
  final bool available;

  ProductPhoto? get photo => photoUrl == null ? null : ProductPhoto(id: 0, url: photoUrl!);

  factory ChatProduct.fromJson(Map<String, dynamic> json) => ChatProduct(
    id: (json['id'] as num).toInt(),
    name: json['name'] as String? ?? '',
    finalPrice: (json['final_price'] as num?)?.toDouble(),
    photoUrl: json['photo_url'] as String?,
    available: json['available'] as bool? ?? false,
  );
}

class ChatMessage {
  const ChatMessage({
    required this.id,
    required this.body,
    required this.fromMe,
    this.senderName,
    this.product,
    this.createdAt,
  });

  final int id;
  final String body;
  final bool fromMe;
  final String? senderName;
  final ChatProduct? product;
  final DateTime? createdAt;

  factory ChatMessage.fromJson(Map<String, dynamic> json) => ChatMessage(
    id: (json['id'] as num).toInt(),
    body: json['body'] as String? ?? '',
    fromMe: json['from_me'] as bool? ?? false,
    senderName: json['sender_name'] as String?,
    product: json['product'] == null ? null : ChatProduct.fromJson(json['product'] as Map<String, dynamic>),
    createdAt: _time(json['created_at']),
  );
}

/// The last message, for the chat list.
class ChatPreview {
  const ChatPreview({required this.body, this.fromMe = false, this.hasProduct = false, this.createdAt});

  final String body;
  final bool fromMe;
  final bool hasProduct;
  final DateTime? createdAt;

  factory ChatPreview.fromJson(Map<String, dynamic> json) => ChatPreview(
    body: json['body'] as String? ?? '',
    fromMe: json['from_me'] as bool? ?? false,
    hasProduct: json['has_product'] as bool? ?? false,
    createdAt: _time(json['created_at']),
  );
}

/// A customer's conversation with one shop (garage or branch).
class Conversation {
  const Conversation({
    required this.id,
    required this.garageId,
    required this.garageName,
    required this.customerName,
    this.garageArea,
    this.garageOpen = true,
    this.garagePhone,
    this.garageWhatsApp,
    this.lastMessage,
    this.unread = 0,
  });

  final int id;
  final int garageId;
  final String garageName;
  final String? garageArea;

  /// False when the shop is not verified any more (customers cannot write).
  final bool garageOpen;
  final String? garagePhone;
  final String? garageWhatsApp;
  final String customerName;
  final ChatPreview? lastMessage;
  final int unread;

  factory Conversation.fromJson(Map<String, dynamic> json) {
    final g = json['garage'] as Map<String, dynamic>;
    final c = json['customer'] as Map<String, dynamic>;
    return Conversation(
      id: (json['id'] as num).toInt(),
      garageId: (g['id'] as num).toInt(),
      garageName: g['name'] as String? ?? '',
      garageArea: g['area'] as String?,
      garageOpen: g['is_open'] as bool? ?? true,
      garagePhone: g['business_phone'] as String?,
      garageWhatsApp: g['whatsapp_number'] as String?,
      customerName: c['name'] as String? ?? '',
      lastMessage: json['last_message'] == null
          ? null
          : ChatPreview.fromJson(json['last_message'] as Map<String, dynamic>),
      unread: (json['unread'] as num?)?.toInt() ?? 0,
    );
  }
}

/// A page of messages, oldest first.
class ChatPage {
  const ChatPage({required this.conversation, this.messages = const [], this.hasMore = false, this.seenUpTo = 0});

  final Conversation conversation;
  final List<ChatMessage> messages;

  /// Older messages can be loaded.
  final bool hasMore;

  /// The other side has read my messages up to this id.
  final int seenUpTo;

  factory ChatPage.fromJson(Map<String, dynamic> json) => ChatPage(
    conversation: Conversation.fromJson(json['conversation'] as Map<String, dynamic>),
    messages: (json['messages'] as List? ?? const [])
        .map((m) => ChatMessage.fromJson(m as Map<String, dynamic>))
        .toList(),
    hasMore: json['has_more'] as bool? ?? false,
    seenUpTo: (json['seen_up_to'] as num?)?.toInt() ?? 0,
  );
}
