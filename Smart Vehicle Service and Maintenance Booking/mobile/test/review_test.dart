import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:smart_vehicle_service/models/app_user.dart';
import 'package:smart_vehicle_service/models/booking.dart';
import 'package:smart_vehicle_service/models/garage.dart';
import 'package:smart_vehicle_service/models/review.dart';

import 'fakes.dart';
import 'features_test.dart' show pumpSignedIn, tap;
import 'quotation_test.dart' show tapDown;

/// Signs in on a very tall screen so whole pages are built.
Future<void> _pump(WidgetTester tester, UserRole role, {FakeBookingApi? bookings, FakeGarageApi? garages}) async {
  await pumpSignedIn(tester, role: role, bookings: bookings, garages: garages);
  tester.view.physicalSize = const Size(1080, 9000);
  await tester.pumpAndSettle();
}

Future<void> _openPast(WidgetTester tester) async {
  await tap(tester, find.text('Bookings'));
  await tap(tester, find.text('History'));
  await tap(tester, find.text('Oil & filter change'));
}

Finder _inDialog(Finder f) => find.descendant(of: find.byType(AlertDialog), matching: f);

Garage _greenline({double average = 0, int count = 0}) => Garage(
  id: 1,
  name: 'Greenline Auto Care',
  businessPhone: '01812345678',
  address: 'House 21, Road 7',
  area: 'Dhanmondi',
  status: GarageStatus.verified,
  averageRating: average,
  reviewCount: count,
  services: const [OfferedService(serviceId: 2, name: 'Brake service', startingPrice: 1000)],
);

void main() {
  group('Customer', () {
    testWidgets('rates a delivered booking, then changes the review', (tester) async {
      final bookings = FakeBookingApi(bookings: [FakeBookingApi.sample(status: BookingStatus.delivered)]);
      await _pump(tester, UserRole.customer, bookings: bookings);
      await _openPast(tester);

      expect(find.byKey(const Key('review-prompt')), findsOneWidget);
      expect(find.text('Rate your service'), findsNWidgets(2)); // status line and section title
      expect(find.text('How was your service at Greenline Auto Care?'), findsOneWidget);

      // Tapping the 4th star opens the form with 4 stars chosen.
      await tapDown(tester, find.byKey(const Key('review-star-4')));
      expect(find.text('Rate Greenline Auto Care'), findsOneWidget);
      expect(_inDialog(find.text('Good')), findsOneWidget);
      await tap(tester, _inDialog(find.byKey(const Key('review-star-5'))));
      expect(_inDialog(find.text('Excellent')), findsOneWidget);
      await tester.enterText(find.byKey(const Key('review-comment')), '  Fixed the squeal in an hour.  ');
      await tap(tester, find.byKey(const Key('review-submit')));

      expect(find.text('Thanks for your review!'), findsOneWidget);
      expect(bookings.lastReviewInput!.rating, 5);
      expect(find.byKey(const Key('review-prompt')), findsNothing);
      expect(find.text('Your review'), findsOneWidget);
      expect(find.text('Excellent'), findsOneWidget);
      expect(find.text('Fixed the squeal in an hour.'), findsOneWidget);
      expect(find.text('“Rated the garage 5 stars”'), findsOneWidget);

      // Change it.
      await tapDown(tester, find.byKey(const Key('review-edit')));
      expect(find.text('Edit your review'), findsOneWidget);
      expect(find.widgetWithText(TextField, 'Fixed the squeal in an hour.'), findsOneWidget); // prefilled
      await tap(tester, _inDialog(find.byKey(const Key('review-star-3'))));
      await tap(tester, find.widgetWithText(FilledButton, 'Save changes'));

      expect(find.text('Review updated'), findsOneWidget);
      expect(find.text('Okay'), findsOneWidget);
      expect(find.textContaining('edited'), findsOneWidget);
      expect(find.text('“Changed the rating from 5 stars to 3 stars”'), findsOneWidget);

      // The booking list shows the stars given.
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('booking-card-rating')), findsOneWidget);
      expect(find.descendant(of: find.byKey(const Key('booking-card-rating')), matching: find.text('3')), findsOneWidget);
    });

    testWidgets('sees the garage reply; an old review can no longer be changed', (tester) async {
      final bookings = FakeBookingApi(bookings: [
        FakeBookingApi.sample(
          status: BookingStatus.delivered,
          review: FakeGarageApi.review(
            rating: 4,
            comment: 'Good work, a bit slow.',
            reply: 'Thanks! We have added a second bay.',
            createdAt: DateTime.now().subtract(const Duration(days: 40)),
          ),
        ),
      ]);
      await _pump(tester, UserRole.customer, bookings: bookings);
      await _openPast(tester);

      expect(find.text('Your review'), findsOneWidget);
      expect(find.text('Nadia R.'), findsNothing); // your own review has no name on it
      expect(find.text('Reply from the garage'), findsOneWidget);
      expect(find.text('Thanks! We have added a second bay.'), findsOneWidget);
      expect(find.byKey(const Key('review-edit')), findsNothing);
      expect(find.byKey(const Key('review-prompt')), findsNothing);
    });

    testWidgets('nothing to rate before the car is delivered', (tester) async {
      final bookings = FakeBookingApi(bookings: [FakeBookingApi.sample(status: BookingStatus.completed)]);
      await _pump(tester, UserRole.customer, bookings: bookings);
      await tap(tester, find.text('Bookings'));
      await tap(tester, find.text('Oil & filter change'));
      expect(find.byKey(const Key('review-prompt')), findsNothing);
      expect(find.text('Your review'), findsNothing);
    });

    testWidgets('sees ratings when choosing a garage, and reads every review', (tester) async {
      final reviews = [
        for (var i = 1; i <= 23; i++)
          FakeGarageApi.review(
            id: i,
            rating: i <= 2 ? 2 : (i.isEven ? 4 : 5),
            comment: 'Review number $i',
            reply: i == 1 ? 'Sorry, we have fixed our booking times.' : null,
          ),
      ];
      final garages = FakeGarageApi(others: [_greenline(average: 4.3, count: 23)], reviews: reviews);
      await _pump(tester, UserRole.customer, garages: garages);

      await tap(tester, find.text('Garages'));
      expect(find.textContaining('4.3  ·  23 reviews', findRichText: true), findsOneWidget);

      await tap(tester, find.text('Greenline Auto Care'));
      expect(find.text('Reviews'), findsOneWidget);
      expect(find.byKey(const Key('review-summary')), findsOneWidget);
      expect(find.text('Review number 1'), findsOneWidget);
      expect(find.text('Review number 3'), findsOneWidget);
      expect(find.text('Review number 4'), findsNothing); // only the latest three
      expect(find.text('Sorry, we have fixed our booking times.'), findsOneWidget);

      await tap(tester, find.byKey(const Key('garage-all-reviews')));
      expect(find.text('Review number 20'), findsOneWidget);
      expect(find.text('Review number 21'), findsNothing);
      await tap(tester, find.byKey(const Key('reviews-more')));
      await tester.scrollUntilVisible(find.text('Review number 23'), 300, scrollable: find.byType(Scrollable).first);
      expect(find.text('Review number 23'), findsOneWidget);
      expect(find.byKey(const Key('reviews-more')), findsNothing);

      // Only the 2-star reviews.
      await tester.scrollUntilVisible(
        find.byKey(const Key('review-filter-2')),
        -300,
        scrollable: find.byType(Scrollable).first,
      );
      await tap(tester, find.byKey(const Key('review-filter-2')));
      expect(find.text('Review number 1'), findsOneWidget);
      expect(find.text('Review number 2'), findsOneWidget);
      expect(find.text('Review number 3'), findsNothing);
      await tap(tester, find.byKey(const Key('review-filter-all')));
      expect(find.text('Review number 3'), findsOneWidget);
    });

    testWidgets('a garage with no reviews says so', (tester) async {
      final garages = FakeGarageApi(others: [_greenline()]);
      await _pump(tester, UserRole.customer, garages: garages);
      await tap(tester, find.text('Garages'));
      expect(find.text('New · no reviews yet'), findsOneWidget);
      await tap(tester, find.text('Greenline Auto Care'));
      expect(find.textContaining('No reviews yet.'), findsOneWidget);
      expect(find.byKey(const Key('review-summary')), findsNothing);
    });
  });

  group('Garage owner', () {
    testWidgets('replies to a review from the booking', (tester) async {
      final bookings = FakeBookingApi(
        role: 'garage_owner',
        bookings: [
          FakeBookingApi.sample(
            status: BookingStatus.delivered,
            role: 'garage_owner',
            review: FakeGarageApi.review(rating: 2, comment: 'Had to wait two hours.'),
          ),
        ],
      );
      await _pump(tester, UserRole.garageOwner, bookings: bookings);
      await _openPast(tester);

      expect(find.text('The customer left a review: reply to it'), findsOneWidget);
      expect(find.text('Customer review'), findsOneWidget);
      expect(find.text('Nadia R.'), findsOneWidget);
      expect(find.text('Poor'), findsOneWidget);
      expect(find.byKey(const Key('review-edit')), findsNothing);

      await tapDown(tester, find.byKey(const Key('review-reply')));
      await tap(tester, find.byKey(const Key('reply-send')));
      expect(find.text('Write a reply.'), findsOneWidget);
      await tester.enterText(find.byKey(const Key('reply-field')), 'Sorry about the wait. Next visit is on us.');
      await tap(tester, find.byKey(const Key('reply-send')));

      expect(find.text('Reply posted'), findsOneWidget);
      expect(find.text('Reply from the garage'), findsOneWidget);
      expect(find.text('Sorry about the wait. Next visit is on us.'), findsOneWidget);
      expect(find.text('Edit reply'), findsOneWidget);
      expect(find.text('The customer left a review: reply to it'), findsNothing);
    });

    testWidgets('reads all reviews from My garage and replies there', (tester) async {
      final r2 = FakeGarageApi.review(id: 2, rating: 2, comment: 'Had to wait two hours.', bookingId: 1);
      final garages = FakeGarageApi(
        mine: _greenline(average: 4, count: 3),
        reviews: [
          FakeGarageApi.review(id: 1, rating: 5, comment: 'Brilliant', reply: 'Thank you!', bookingId: 3),
          r2,
          FakeGarageApi.review(id: 3, rating: 5, comment: 'Fast and fair', bookingId: 4),
        ],
      );
      final bookings = FakeBookingApi(
        role: 'garage_owner',
        garageApi: garages,
        bookings: [FakeBookingApi.sample(status: BookingStatus.delivered, role: 'garage_owner', review: r2)],
      );
      await _pump(tester, UserRole.garageOwner, bookings: bookings, garages: garages);

      await tap(tester, find.text('My garage'));
      expect(
        find.descendant(
          of: find.byKey(const Key('garage-reviews')),
          matching: find.textContaining('4.0  ·  3 reviews', findRichText: true),
        ),
        findsOneWidget,
      );
      await tap(tester, find.byKey(const Key('garage-reviews')));

      expect(find.text('Your reviews'), findsOneWidget);
      expect(tester.widget<Text>(find.byKey(const Key('review-average'))).data, '4.0');
      expect(find.text('Edit reply'), findsOneWidget); // review 1
      expect(find.text('Reply'), findsNWidgets(2));

      await tap(tester, find.byKey(const Key('review-bar-2')));
      expect(find.text('Brilliant'), findsNothing);
      expect(find.text('Had to wait two hours.'), findsOneWidget);

      await tap(tester, find.byKey(const Key('review-2-reply-button')));
      await tester.enterText(find.byKey(const Key('reply-field')), 'Sorry, we have added a second bay.');
      await tap(tester, find.byKey(const Key('reply-send')));

      expect(find.text('Reply posted'), findsOneWidget);
      expect(find.byKey(const Key('review-2-reply')), findsOneWidget);
      expect(find.text('Sorry, we have added a second bay.'), findsOneWidget);
      expect(bookings.bookings.single.review!.reply, 'Sorry, we have added a second bay.');
    });
  });

  test('review summary parses the star breakdown', () {
    final s = ReviewSummary.fromJson({
      'average_rating': 3.5,
      'review_count': 2,
      'breakdown': {'5': 1, '4': 0, '3': 0, '2': 1, '1': 0},
    });
    expect(s.average, 3.5);
    expect(s.countFor(5), 1);
    expect(s.countFor(2), 1);
    expect(ratingLabel(1), 'Very poor');
  });
}
