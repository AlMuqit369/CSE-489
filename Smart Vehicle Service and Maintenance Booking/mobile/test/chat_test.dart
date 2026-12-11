import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:smart_vehicle_service/models/app_user.dart';
import 'package:smart_vehicle_service/models/chat.dart';
import 'package:smart_vehicle_service/models/garage.dart';

import 'fakes.dart';
import 'features_test.dart' show pumpSignedIn, tap;

Future<void> _tall(WidgetTester tester) async {
  tester.view.physicalSize = const Size(1080, 4000);
  await tester.pumpAndSettle();
}

Finder _inMessage(int id, String text) =>
    find.descendant(of: find.byKey(Key('chat-message-$id')), matching: find.text(text));

void main() {
  testWidgets('customer asks a shop about a product and reads the reply', (tester) async {
    final chats = FakeChatApi(shops: {1: 'Greenline Auto Care'});
    final products = FakeProductApi(products: [FakeProductApi.make(7, 'Front brake pads', price: 4200, salePrice: 3900)]);
    await pumpSignedIn(tester, role: UserRole.customer, chats: chats, products: products);
    await _tall(tester);

    // From the product page: the product is attached and a question typed in.
    await tap(tester, find.descendant(of: find.byType(NavigationBar), matching: find.text('Shop')));
    await tap(tester, find.byKey(const Key('product-7')));
    await tap(tester, find.byKey(const Key('product-message')));
    expect(find.text('Say hello'), findsOneWidget);
    expect(find.byKey(const Key('chat-attachment')), findsOneWidget);
    expect(find.text('Asking about'), findsOneWidget);
    expect(find.text('Hi, is this available?'), findsOneWidget);
    await tap(tester, find.byKey(const Key('chat-send')));
    expect(chats.sent.single.$2, 'Hi, is this available?');
    expect(chats.sent.single.$3, 7);
    expect(find.byKey(const Key('chat-attachment')), findsNothing);
    final mine = chats.chats.values.single.messages.single;
    expect(_inMessage(mine.id, 'Hi, is this available?'), findsOneWidget);
    expect(find.byKey(Key('chat-product-7')), findsOneWidget);

    // A blank message cannot be sent.
    expect(tester.widget<IconButton>(find.byKey(const Key('chat-send'))).onPressed, isNull);

    // The shop answers and has read my message.
    final chat = chats.chats.values.single;
    chats.receive(chat.conversation.id, 'Yes, 6 sets in stock.');
    chat.seenUpTo = mine.id;
    await tester.pageBack();
    await tester.pumpAndSettle();
    await tester.pageBack();
    await tester.pumpAndSettle();
    await tap(tester, find.descendant(of: find.byType(NavigationBar), matching: find.text('Home')));

    await tap(tester, find.byKey(const Key('home-chats')));
    expect(find.text('Greenline Auto Care'), findsOneWidget);
    expect(find.text('Yes, 6 sets in stock.'), findsOneWidget);
    expect(find.byKey(Key('chat-unread-${chat.conversation.id}')), findsOneWidget);
    await tap(tester, find.byKey(Key('chat-${chat.conversation.id}')));
    expect(find.text('Yes, 6 sets in stock.'), findsOneWidget);
    expect(find.byKey(const Key('chat-seen')), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.byKey(Key('chat-unread-${chat.conversation.id}')), findsNothing);
  });

  testWidgets('shop owner sees unread customer messages and replies', (tester) async {
    final chats = FakeChatApi();
    final chat = chats.addChat(1, 'Greenline Auto Care', customer: 'Rina Akter');
    chats.receive(chat.conversation.id, 'Is this still available?',
        product: const ChatProduct(id: 3, name: 'Wiper blade 22"', available: false));
    await pumpSignedIn(tester, role: UserRole.garageOwner, chats: chats);
    await _tall(tester);

    expect(find.text('1 unread message from customers'), findsOneWidget);
    await tap(tester, find.byKey(const Key('home-messages')));
    expect(find.text('Rina Akter'), findsOneWidget);
    await tap(tester, find.byKey(Key('chat-${chat.conversation.id}')));
    expect(find.text('Customer · Greenline Auto Care'), findsOneWidget);
    expect(find.text('No longer in the shop'), findsOneWidget);
    expect(find.byKey(const Key('chat-whatsapp')), findsNothing); // the customer's number is private

    await tester.enterText(find.byKey(const Key('chat-input')), 'Sorry, sold out. Back next week.');
    await tester.pump();
    await tap(tester, find.byKey(const Key('chat-send')));
    expect(chats.sent.single.$2, 'Sorry, sold out. Back next week.');
    expect(find.text('Sorry, sold out. Back next week.'), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.text('You: Sorry, sold out. Back next week.'), findsOneWidget);
  });

  testWidgets('long chats load earlier messages; a closed shop cannot be written to', (tester) async {
    final chats = FakeChatApi(shops: {1: 'Greenline Auto Care'}, pageSize: 50);
    final chat = chats.addChat(1, 'Greenline Auto Care');
    for (var i = 0; i < 60; i++) {
      chats.receive(chat.conversation.id, 'Message $i');
    }
    chats.closedShops = {1};
    final garages = FakeGarageApi(others: [
      const Garage(
        id: 1,
        name: 'Greenline Auto Care',
        businessPhone: '01811111111',
        address: 'Road 7, Dhanmondi',
        area: 'Dhanmondi',
        status: GarageStatus.verified,
      ),
    ]);
    await pumpSignedIn(tester, role: UserRole.customer, chats: chats, garages: garages);
    await _tall(tester);

    // From the garage page.
    await tap(tester, find.text('Garages'));
    await tap(tester, find.text('Greenline Auto Care'));
    await tap(tester, find.byKey(const Key('garage-message')));
    expect(find.text('Message 59'), findsOneWidget);
    expect(find.text('Message 9', skipOffstage: false), findsNothing);
    await tester.drag(find.byKey(const Key('chat-messages')), const Offset(0, 20000));
    await tester.pumpAndSettle();
    await tap(tester, find.byKey(const Key('chat-older')));
    await tester.drag(find.byKey(const Key('chat-messages')), const Offset(0, 20000));
    await tester.pumpAndSettle();
    expect(find.text('Message 0'), findsOneWidget);
    expect(find.byKey(const Key('chat-older'), skipOffstage: false), findsNothing);

    expect(find.text('This shop is not taking messages right now.'), findsOneWidget);
    expect(tester.widget<TextField>(find.byKey(const Key('chat-input'))).enabled, isFalse);
  });
}
