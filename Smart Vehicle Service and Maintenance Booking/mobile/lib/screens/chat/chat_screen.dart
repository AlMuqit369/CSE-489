import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../models/app_user.dart';
import '../../models/chat.dart';
import '../../models/product.dart';
import '../../services/api_client.dart';
import '../../services/chat_api.dart';
import '../../services/links.dart';
import '../../state/auth_controller.dart';
import '../../state/chat_controller.dart';
import '../../theme/app_theme.dart';
import '../../widgets/common.dart';
import '../../widgets/product_widgets.dart';
import '../shop/product_details_screen.dart';

/// Opens (or reopens) the customer's chat with a shop, asking about
/// [product] when given.
Future<void> openShopChat(BuildContext context, {required int garageId, Product? product}) async {
  try {
    final (conversation, _) = await context.read<ChatApi>().open(garageId);
    if (!context.mounted) return;
    await Navigator.of(context).push(MaterialPageRoute(
      builder: (_) => ChatScreen(conversationId: conversation.id, initial: conversation, askAbout: product),
    ));
  } on ApiException catch (e) {
    if (context.mounted) showSnack(context, e.message);
  }
}

/// One conversation: messages (newest at the bottom), product cards, "Seen",
/// and a box to write. New messages are fetched every few seconds.
class ChatScreen extends StatefulWidget {
  const ChatScreen({super.key, required this.conversationId, this.initial, this.askAbout});

  final int conversationId;

  /// Shown while the messages load.
  final Conversation? initial;

  /// A product to ask about: attached to the first message sent.
  final Product? askAbout;

  @override
  State<ChatScreen> createState() => _ChatScreenState();
}

class _ChatScreenState extends State<ChatScreen> {
  late final _text = TextEditingController(text: widget.askAbout == null ? '' : 'Hi, is this available?');
  late Conversation? _conversation = widget.initial;
  late Product? _attached = widget.askAbout;

  List<ChatMessage> _messages = const [];
  bool _hasMore = false;
  int _seenUpTo = 0;
  bool _loading = true;
  bool _loadingOlder = false;
  bool _sending = false;
  String? _error;
  Timer? _poll;

  ChatApi get _api => context.read<ChatApi>();
  bool get _isCustomer => context.read<AuthController>().user?.role == UserRole.customer;

  @override
  void initState() {
    super.initState();
    _load();
    final every = context.read<ChatSettings>().openChatEvery;
    if (every != null) _poll = Timer.periodic(every, (_) => _fetchNew());
  }

  @override
  void dispose() {
    _poll?.cancel();
    _text.dispose();
    super.dispose();
  }

  void _apply(ChatPage page) {
    _conversation = page.conversation;
    _seenUpTo = page.seenUpTo;
  }

  Future<void> _load() async {
    try {
      final page = await _api.messages(widget.conversationId);
      if (!mounted) return;
      setState(() {
        _apply(page);
        _messages = page.messages;
        _hasMore = page.hasMore;
        _error = null;
      });
      context.read<ChatController>().refreshUnread();
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _fetchNew() async {
    if (_loading || _sending) return;
    try {
      final page = await _api.messages(widget.conversationId, after: _messages.isEmpty ? 0 : _messages.last.id);
      if (!mounted) return;
      final known = _messages.map((m) => m.id).toSet();
      final fresh = page.messages.where((m) => !known.contains(m.id)).toList();
      setState(() {
        _apply(page);
        if (fresh.isNotEmpty) _messages = [..._messages, ...fresh];
      });
      if (fresh.isNotEmpty && mounted) context.read<ChatController>().refreshUnread();
    } on ApiException {
      // Try again on the next tick.
    }
  }

  Future<void> _loadOlder() async {
    if (_messages.isEmpty) return;
    setState(() => _loadingOlder = true);
    try {
      final page = await _api.messages(widget.conversationId, before: _messages.first.id);
      if (!mounted) return;
      setState(() {
        _messages = [...page.messages, ..._messages];
        _hasMore = page.hasMore;
      });
    } on ApiException catch (e) {
      if (mounted) showSnack(context, e.message);
    } finally {
      if (mounted) setState(() => _loadingOlder = false);
    }
  }

  Future<void> _send() async {
    final body = _text.text.trim();
    if (body.isEmpty || _sending) return;
    setState(() => _sending = true);
    try {
      final message = await _api.send(widget.conversationId, body, productId: _attached?.id);
      if (!mounted) return;
      setState(() {
        _messages = [..._messages, message];
        _attached = null;
        _text.clear();
      });
    } on ApiException catch (e) {
      if (mounted) showSnack(context, e.fieldErrors['body'] ?? e.fieldErrors['product_id'] ?? e.message);
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  Future<void> _launch(Uri uri, String what) async {
    final opened = await context.read<Links>().open(uri);
    if (!opened && mounted) showSnack(context, 'Could not open $what on this device.');
  }

  @override
  Widget build(BuildContext context) {
    final c = _conversation;
    final customer = _isCustomer;
    return Scaffold(
      appBar: AppBar(
        backgroundColor: AppColors.mint,
        titleSpacing: 0,
        title: c == null
            ? const Text('Chat')
            : Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(customer ? c.garageName : c.customerName, overflow: TextOverflow.ellipsis),
                  Text(
                    customer ? (c.garageArea ?? 'Shop') : 'Customer · ${c.garageName}',
                    style: const TextStyle(fontSize: 12, color: AppColors.muted),
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
              ),
        actions: [
          if (customer && c?.garageWhatsApp != null)
            IconButton(
              key: const Key('chat-whatsapp'),
              tooltip: 'WhatsApp',
              icon: const Icon(Icons.chat_outlined),
              onPressed: () => _launch(Links.whatsApp(c!.garageWhatsApp!), 'WhatsApp'),
            ),
          if (customer && c?.garagePhone != null)
            IconButton(
              key: const Key('chat-call'),
              tooltip: 'Call',
              icon: const Icon(Icons.call_outlined),
              onPressed: () => _launch(Links.call(c!.garagePhone!), 'the phone app'),
            ),
        ],
      ),
      body: SafeArea(
        child: Column(
          children: [
            if (c != null && !c.garageOpen)
              Container(
                width: double.infinity,
                color: AppColors.accent.withValues(alpha: 0.15),
                padding: const EdgeInsets.all(12),
                child: Text(
                  customer
                      ? 'This shop is not taking messages right now.'
                      : 'Your shop is not verified right now; customers cannot write to you.',
                  key: const Key('chat-closed'),
                ),
              ),
            Expanded(child: _body()),
            if (_attached != null) _attachment(_attached!),
            _composer(enabled: c == null || c.garageOpen || !customer),
          ],
        ),
      ),
    );
  }

  Widget _body() {
    if (_loading && _messages.isEmpty) return const Center(child: CircularProgressIndicator());
    if (_error != null && _messages.isEmpty) {
      return EmptyState(icon: Icons.cloud_off_outlined, title: 'Could not load the chat', message: _error);
    }
    if (_messages.isEmpty) {
      return EmptyState(
        icon: Icons.forum_outlined,
        title: 'Say hello',
        message: _isCustomer
            ? 'Ask about a part, a price or a service. The shop answers here.'
            : 'No messages yet.',
      );
    }
    final lastMine = _messages.lastWhere((m) => m.fromMe, orElse: () => const ChatMessage(id: -1, body: '', fromMe: true));
    final items = <Widget>[];
    DateTime? day;
    for (final m in _messages) {
      final t = m.createdAt;
      if (t != null && (day == null || !DateUtils.isSameDay(day, t))) {
        day = t;
        items.add(_DayLabel(DateUtils.isSameDay(t, DateTime.now()) ? 'Today' : formatDate(t)));
      }
      items.add(_Bubble(
        message: m,
        seen: m.id == lastMine.id && _seenUpTo >= m.id,
        onProduct: m.product != null && m.product!.available && _isCustomer
            ? () => Navigator.of(context).push(MaterialPageRoute(
                  builder: (_) => ProductDetailsScreen(productId: m.product!.id),
                ))
            : null,
      ));
    }
    // Reversed so the newest message sits at the bottom, above the keyboard.
    return ListView(
      key: const Key('chat-messages'),
      reverse: true,
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
      children: [
        ...items.reversed,
        if (_hasMore)
          Center(
            child: TextButton(
              key: const Key('chat-older'),
              onPressed: _loadingOlder ? null : _loadOlder,
              child: Text(_loadingOlder ? 'Loading…' : 'Load earlier messages'),
            ),
          ),
      ],
    );
  }

  Widget _attachment(Product p) {
    return Container(
      key: const Key('chat-attachment'),
      color: Colors.white,
      padding: const EdgeInsets.fromLTRB(12, 8, 4, 0),
      child: Row(
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(8),
            child: SizedBox.square(dimension: 40, child: ProductImage(photo: p.cover, category: p.category, iconSize: 20)),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('Asking about', style: TextStyle(fontSize: 11, color: AppColors.muted)),
                Text(p.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w600)),
              ],
            ),
          ),
          IconButton(
            key: const Key('chat-attachment-remove'),
            tooltip: 'Remove product',
            icon: const Icon(Icons.close),
            onPressed: () => setState(() => _attached = null),
          ),
        ],
      ),
    );
  }

  Widget _composer({required bool enabled}) {
    return Container(
      color: Colors.white,
      padding: const EdgeInsets.fromLTRB(12, 8, 8, 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Expanded(
            child: TextField(
              key: const Key('chat-input'),
              controller: _text,
              enabled: enabled,
              minLines: 1,
              maxLines: 5,
              maxLength: 2000,
              textCapitalization: TextCapitalization.sentences,
              decoration: const InputDecoration(hintText: 'Write a message', counterText: '', isDense: true),
              onChanged: (_) => setState(() {}),
            ),
          ),
          const SizedBox(width: 6),
          IconButton.filled(
            key: const Key('chat-send'),
            tooltip: 'Send',
            onPressed: enabled && !_sending && _text.text.trim().isNotEmpty ? _send : null,
            icon: _sending
                ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                : const Icon(Icons.send),
          ),
        ],
      ),
    );
  }
}

class _DayLabel extends StatelessWidget {
  const _DayLabel(this.label);

  final String label;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Center(child: Text(label, style: const TextStyle(fontSize: 12, color: AppColors.muted))),
    );
  }
}

class _Bubble extends StatelessWidget {
  const _Bubble({required this.message, this.seen = false, this.onProduct});

  final ChatMessage message;
  final bool seen;
  final VoidCallback? onProduct;

  @override
  Widget build(BuildContext context) {
    final m = message;
    final mine = m.fromMe;
    final fg = mine ? Colors.white : AppColors.primaryDark;
    return Align(
      alignment: mine ? Alignment.centerRight : Alignment.centerLeft,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: MediaQuery.sizeOf(context).width * 0.78),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 3),
          child: Column(
            crossAxisAlignment: mine ? CrossAxisAlignment.end : CrossAxisAlignment.start,
            children: [
              Container(
                key: Key('chat-message-${m.id}'),
                padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
                decoration: BoxDecoration(
                  color: mine ? AppColors.primary : Colors.white,
                  borderRadius: BorderRadius.only(
                    topLeft: const Radius.circular(16),
                    topRight: const Radius.circular(16),
                    bottomLeft: Radius.circular(mine ? 16 : 4),
                    bottomRight: Radius.circular(mine ? 4 : 16),
                  ),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (m.product case final p?) ...[
                      _ProductCard(product: p, mine: mine, onTap: onProduct),
                      const SizedBox(height: 6),
                    ],
                    Text(m.body, style: TextStyle(color: fg, height: 1.3)),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.only(top: 2, left: 4, right: 4),
                child: Text(
                  [
                    if (m.createdAt != null) formatTime(m.createdAt!),
                    if (seen) 'Seen',
                  ].join(' · '),
                  key: seen ? const Key('chat-seen') : null,
                  style: const TextStyle(fontSize: 11, color: AppColors.muted),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ProductCard extends StatelessWidget {
  const _ProductCard({required this.product, required this.mine, this.onTap});

  final ChatProduct product;
  final bool mine;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final p = product;
    return Material(
      color: mine ? Colors.white.withValues(alpha: 0.15) : AppColors.mint,
      borderRadius: BorderRadius.circular(10),
      child: InkWell(
        key: Key('chat-product-${p.id}'),
        onTap: onTap,
        borderRadius: BorderRadius.circular(10),
        child: Padding(
          padding: const EdgeInsets.all(6),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(6),
                child: SizedBox.square(dimension: 44, child: ProductImage(photo: p.photo, iconSize: 20)),
              ),
              const SizedBox(width: 8),
              Flexible(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      p.name,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontWeight: FontWeight.w600, color: mine ? Colors.white : AppColors.primaryDark),
                    ),
                    Text(
                      !p.available
                          ? 'No longer in the shop'
                          : p.finalPrice == null
                              ? ''
                              : formatBdt(p.finalPrice!),
                      style: TextStyle(fontSize: 12, color: mine ? Colors.white70 : AppColors.muted),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
