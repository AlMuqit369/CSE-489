import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../models/app_user.dart';
import '../../models/chat.dart';
import '../../state/auth_controller.dart';
import '../../state/chat_controller.dart';
import '../../theme/app_theme.dart';
import '../../widgets/common.dart';
import 'chat_screen.dart';

/// The signed-in customer's chats with shops, or a shop owner's chats with
/// customers (all branches), newest first, with unread counts.
class ChatsScreen extends StatefulWidget {
  const ChatsScreen({super.key});

  @override
  State<ChatsScreen> createState() => _ChatsScreenState();
}

class _ChatsScreenState extends State<ChatsScreen> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => context.read<ChatController>().load());
  }

  Future<void> _open(Conversation c) async {
    await Navigator.of(context).push(MaterialPageRoute(
      builder: (_) => ChatScreen(conversationId: c.id, initial: c),
    ));
    if (mounted) context.read<ChatController>().load();
  }

  @override
  Widget build(BuildContext context) {
    final chats = context.watch<ChatController>();
    final customer = context.watch<AuthController>().user?.role == UserRole.customer;
    final Widget body;
    if (!chats.hasLoaded && chats.error == null) {
      body = const Center(child: CircularProgressIndicator());
    } else if (chats.error != null && chats.conversations.isEmpty) {
      body = ListView(children: [
        EmptyState(icon: Icons.cloud_off_outlined, title: 'Could not load your messages', message: chats.error),
      ]);
    } else if (chats.conversations.isEmpty) {
      body = ListView(children: [
        EmptyState(
          icon: Icons.forum_outlined,
          title: 'No messages yet',
          message: customer
              ? 'Tap "Message the shop" on a product or a garage page to ask a question.'
              : 'Questions from customers about your products and services show up here.',
        ),
      ]);
    } else {
      body = ListView.separated(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
        itemCount: chats.conversations.length,
        separatorBuilder: (_, _) => const SizedBox(height: 8),
        itemBuilder: (_, i) => _ChatTile(
          conversation: chats.conversations[i],
          customer: customer,
          onTap: () => _open(chats.conversations[i]),
        ),
      );
    }
    return Scaffold(
      appBar: AppBar(backgroundColor: AppColors.mint, title: const Text('Messages')),
      body: RefreshIndicator(onRefresh: chats.load, child: body),
    );
  }
}

/// "10:30 AM" today, else "Mon, 8 Dec 2026".
String _when(DateTime t) => DateUtils.isSameDay(t, DateTime.now()) ? formatTime(t) : formatDate(t);

class _ChatTile extends StatelessWidget {
  const _ChatTile({required this.conversation, required this.customer, this.onTap});

  final Conversation conversation;
  final bool customer;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final c = conversation;
    final last = c.lastMessage;
    final title = customer ? c.garageName : c.customerName;
    final unread = c.unread > 0;
    return AppCard(
      key: Key('chat-${c.id}'),
      onTap: onTap,
      padding: const EdgeInsets.all(12),
      child: Row(
        children: [
          CircleAvatar(
            backgroundColor: AppColors.mint,
            child: customer
                ? const Icon(Icons.storefront_outlined, color: AppColors.primary)
                : Text(title.isEmpty ? '?' : title[0].toUpperCase(),
                    style: const TextStyle(color: AppColors.primary, fontWeight: FontWeight.w700)),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: TextStyle(fontWeight: unread ? FontWeight.w700 : FontWeight.w600)),
                if (!customer) Text(c.garageName, style: const TextStyle(fontSize: 12, color: AppColors.muted)),
                if (last != null)
                  Row(
                    children: [
                      if (last.hasProduct) ...[
                        const Icon(Icons.inventory_2_outlined, size: 14, color: AppColors.muted),
                        const SizedBox(width: 4),
                      ],
                      Expanded(
                        child: Text(
                          '${last.fromMe ? 'You: ' : ''}${last.body}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(color: unread ? AppColors.primaryDark : AppColors.muted),
                        ),
                      ),
                    ],
                  ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              if (last?.createdAt != null)
                Text(_when(last!.createdAt!), style: const TextStyle(fontSize: 11, color: AppColors.muted)),
              if (unread) ...[
                const SizedBox(height: 4),
                Badge(key: Key('chat-unread-${c.id}'), label: Text('${c.unread}'), backgroundColor: AppColors.primary),
              ],
            ],
          ),
        ],
      ),
    );
  }
}
