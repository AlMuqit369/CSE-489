import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:smart_vehicle_service/models/app_user.dart';
import 'package:smart_vehicle_service/models/booking.dart';
import 'package:smart_vehicle_service/models/quotation.dart';

import 'fakes.dart';
import 'features_test.dart' show pumpSignedIn, tap;

/// Taps [finder] after clearing snack bars, which can cover bottom buttons.
Future<void> tapDown(WidgetTester tester, Finder finder) async {
  tester.state<ScaffoldMessengerState>(find.byType(ScaffoldMessenger).first).clearSnackBars();
  await tester.pumpAndSettle();
  await tap(tester, finder);
}

/// Signs in on a very tall screen, so long pages are fully built and on
/// screen (lists build their lower parts lazily).
Future<void> pumpTall(WidgetTester tester, {required UserRole role, required FakeBookingApi bookings}) async {
  await pumpSignedIn(tester, role: role, bookings: bookings);
  tester.view.physicalSize = const Size(1080, 9000);
  await tester.pumpAndSettle();
}

/// Opens the only booking from the Bookings tab.
Future<void> openBooking(WidgetTester tester, {String tab = 'Upcoming'}) async {
  await tap(tester, find.text('Bookings'));
  await tap(tester, find.textContaining(tab).first);
  await tap(tester, find.text('Oil & filter change'));
}

void main() {
  group('Garage owner: inspection and quotation', () {
    testWidgets('inspects, writes the report and sends an itemised quotation', (tester) async {
      final bookings = FakeBookingApi(
        role: 'garage_owner',
        bookings: [
          FakeBookingApi.sample(
            status: BookingStatus.confirmed,
            role: 'garage_owner',
            next: const [BookingStatus.inspection, BookingStatus.inProgress, BookingStatus.cancelled],
          ),
        ],
      );
      await pumpTall(tester, role: UserRole.garageOwner, bookings: bookings);
      await openBooking(tester);

      // Simple jobs can still start at the listed price.
      expect(find.text('Start service at the listed price'), findsOneWidget);
      await tapDown(tester, find.byKey(const Key('booking-action-inspection')));
      expect(find.text('INSPECTION'), findsOneWidget);
      expect(find.text('Write the inspection report'), findsOneWidget);
      expect(find.byKey(const Key('quotation-send')), findsNothing); // report first

      // --- Inspection report ---
      await tapDown(tester, find.byKey(const Key('inspection-edit')));
      expect(find.text('Inspection report'), findsWidgets);
      await tester.enterText(find.byKey(const Key('inspection-odometer')), '52340');
      await tapDown(tester, find.byKey(const Key('inspection-item-1-urgent'))); // Brakes
      await tester.enterText(find.byKey(const Key('inspection-item-1-notes')), 'Pads below 2 mm');
      await tester.enterText(find.byKey(const Key('inspection-item-1-action')), 'Replace front pads');
      await tapDown(tester, find.byKey(const Key('inspection-item-2-good'))); // Tyres
      await tapDown(tester, find.byKey(const Key('inspection-add-item')));
      await tester.enterText(find.byKey(const Key('inspection-new-item')), 'Wiper blades');
      await tapDown(tester, find.byKey(const Key('inspection-new-item-add')));
      expect(find.text('3 checked'), findsOneWidget);

      await tapDown(tester, find.byKey(const Key('inspection-save')));
      expect(find.text('Describe what you found (at least 5 characters).'), findsOneWidget);
      await tester.enterText(find.byKey(const Key('inspection-summary')), 'Front pads worn; wipers streak.');
      await tapDown(tester, find.byKey(const Key('inspection-save')));

      final report = bookings.bookings.single.inspection!;
      expect(report.odometerKm, 52340);
      expect(report.findings.map((f) => f.itemName), ['Brakes', 'Tyres', 'Wiper blades']);
      expect(report.findings.first.recommendedAction, 'Replace front pads');
      expect(report.findings.last.condition, FindingCondition.attention);
      // Back on the booking: the report and the next step.
      expect(find.byKey(const Key('inspection-card')), findsOneWidget);
      expect(find.text('1 urgent'), findsOneWidget);
      expect(find.text('Recommended: Replace front pads'), findsOneWidget);
      expect(find.text('Send the quotation to the customer'), findsOneWidget);

      // --- Quotation ---
      await tapDown(tester, find.byKey(const Key('quotation-send')));
      expect(find.text('New quotation'), findsOneWidget);
      // Starts with the booked service as a labour line at its listed price.
      expect(find.text('Oil & filter change'), findsOneWidget);
      await tapDown(tester, find.byKey(const Key('quote-add-part')));
      await tester.enterText(find.byKey(const Key('quote-line-1-desc')), 'Brake pads');
      await tester.enterText(find.byKey(const Key('quote-line-1-qty')), '2');
      await tester.enterText(find.byKey(const Key('quote-line-1-price')), '1500');
      await tester.enterText(find.byKey(const Key('quote-tax')), '5');
      await tester.pumpAndSettle();
      // (2500 + 2 × 1500) × 1.05
      expect(tester.widget<Text>(find.byKey(const Key('quote-total'))).data, '৳5,775');

      // A line without a description is caught before sending.
      await tapDown(tester, find.byKey(const Key('quote-add-fee')));
      await tapDown(tester, find.byKey(const Key('quote-send')));
      expect(find.text('Describe this line.'), findsOneWidget);
      await tapDown(tester, find.byKey(const Key('quote-line-2-remove')));
      await tapDown(tester, find.byKey(const Key('quote-send')));

      final draft = bookings.lastDraft!;
      expect(draft.items, hasLength(2));
      expect(draft.items[1].type, QuoteItemType.part);
      expect(draft.taxPercent, 5);
      expect(find.text('AWAITING APPROVAL'), findsOneWidget);
      expect(find.byKey(const Key('quotation-1')), findsOneWidget);
      expect(find.text('Waiting for approval'), findsOneWidget);
      expect(find.text('৳5,775 quoted'), findsOneWidget);
      expect(find.text('Waiting for the customer to approve'), findsOneWidget);
      expect(find.text('Send a new version'), findsOneWidget);
    });

    testWidgets('quotes extra work during a repair, keeping earlier versions', (tester) async {
      final bookings = FakeBookingApi(
        role: 'garage_owner',
        bookings: [
          FakeBookingApi.sample(
            status: BookingStatus.inProgress,
            role: 'garage_owner',
            next: const [BookingStatus.completed],
            inspection: FakeBookingApi.sampleInspection,
            quotations: [FakeBookingApi.quotation(id: 7, status: QuotationStatus.approved)],
          ),
        ],
      );
      await pumpTall(tester, role: UserRole.garageOwner, bookings: bookings);
      await openBooking(tester);

      expect(find.text('৳5,000 quoted'), findsOneWidget);
      expect(find.text('Approved quotation'), findsOneWidget);
      expect(find.byKey(const Key('inspection-edit')), findsNothing); // report is locked
      await tapDown(tester, find.text('Quote extra work'));

      expect(find.text('Quotation v2'), findsOneWidget);
      expect(find.textContaining('replaces the approved quotation (৳5,000)'), findsOneWidget);
      // Starts from the approved lines.
      expect(find.text('Front brake pads'), findsOneWidget);
      await tapDown(tester, find.byKey(const Key('quote-add-part')));
      await tester.enterText(find.byKey(const Key('quote-line-2-desc')), 'Brake fluid');
      await tester.enterText(find.byKey(const Key('quote-line-2-price')), '900');
      await tapDown(tester, find.byKey(const Key('quote-send')));

      expect(bookings.bookings.single.status, BookingStatus.quotationPending);
      expect(find.text('Version 2'), findsOneWidget);
      await tapDown(tester, find.byKey(const Key('quotation-history')));
      expect(find.text('Earlier versions (1)'), findsOneWidget);
      expect(find.text('Version 1'), findsOneWidget);
      expect(find.text('Approved'), findsOneWidget);
    });
  });

  group('Customer: answering a quotation', () {
    Booking quoted({List<Quotation>? quotations}) => FakeBookingApi.sample(
      status: BookingStatus.quotationPending,
      inspection: FakeBookingApi.sampleInspection,
      quotations: quotations ?? [FakeBookingApi.quotation(id: 7, garageNote: 'Pads are below 2 mm.')],
    );

    testWidgets('reviews the report and approves the quotation', (tester) async {
      final bookings = FakeBookingApi(bookings: [quoted()]);
      await pumpTall(tester, role: UserRole.customer, bookings: bookings);

      await tap(tester, find.text('Bookings'));
      expect(find.text('৳5,000 quoted'), findsOneWidget); // on the list card
      await tapDown(tester, find.text('Oil & filter change'));

      expect(find.text('Review the quotation below and approve it'), findsOneWidget);
      expect(find.text('Waiting for your approval'), findsOneWidget);
      expect(find.text('Pads below 2 mm'), findsOneWidget); // inspection finding
      expect(find.text('Garage: Pads are below 2 mm.'), findsOneWidget);
      expect(tester.widget<Text>(find.byKey(const Key('quotation-total-1'))).data, '৳5,000');
      expect(find.byKey(const Key('inspection-edit')), findsNothing);
      expect(find.byKey(const Key('quotation-send')), findsNothing);

      await tapDown(tester, find.byKey(const Key('quote-approve')));
      expect(find.text('Approve ৳5,000?'), findsOneWidget);
      await tapDown(tester, find.byKey(const Key('reason-confirm')));

      expect(bookings.bookings.single.status, BookingStatus.approved);
      expect(find.text('APPROVED'), findsOneWidget);
      expect(find.text('Approved quotation'), findsOneWidget);
      expect(find.byKey(const Key('quote-approve')), findsNothing);
    });

    testWidgets('asking for changes needs a note and goes back to the garage', (tester) async {
      final bookings = FakeBookingApi(bookings: [quoted()]);
      await pumpTall(tester, role: UserRole.customer, bookings: bookings);
      await openBooking(tester);

      await tapDown(tester, find.byKey(const Key('quote-revise')));
      await tapDown(tester, find.byKey(const Key('reason-confirm')));
      expect(find.text('Tell the garage what to change.'), findsOneWidget);
      await tester.enterText(find.byKey(const Key('reason-field')), 'Please quote cheaper pads');
      await tapDown(tester, find.byKey(const Key('reason-confirm')));

      final b = bookings.bookings.single;
      expect(b.status, BookingStatus.inspection);
      expect(b.latestQuotation!.status, QuotationStatus.revisionRequested);
      expect(find.text('Changes requested'), findsOneWidget);
      expect(find.text('You: Please quote cheaper pads'), findsOneWidget);
      expect(find.text('The garage is inspecting your vehicle'), findsOneWidget);
    });

    testWidgets('declining the first quotation cancels the booking', (tester) async {
      final bookings = FakeBookingApi(bookings: [quoted()]);
      await pumpTall(tester, role: UserRole.customer, bookings: bookings);
      await openBooking(tester);

      await tapDown(tester, find.byKey(const Key('quote-decline')));
      expect(find.text('Decline the quotation?'), findsOneWidget);
      expect(find.text('This cancels the booking. Collect your vehicle from the garage.'), findsOneWidget);
      await tapDown(tester, find.byKey(const Key('reason-confirm')));

      expect(bookings.bookings.single.status, BookingStatus.cancelled);
      expect(find.text('CANCELLED'), findsOneWidget);
      expect(find.text('Declined'), findsOneWidget);
    });

    testWidgets('declining extra work keeps the approved job', (tester) async {
      final bookings = FakeBookingApi(
        bookings: [
          quoted(
            quotations: [
              FakeBookingApi.quotation(
                id: 8,
                version: 2,
                items: const [
                  QuotationItem(
                    type: QuoteItemType.part,
                    description: 'Front brake pads',
                    quantity: 1,
                    unitPrice: 4200,
                  ),
                  QuotationItem(type: QuoteItemType.part, description: 'Brake fluid', quantity: 1, unitPrice: 900),
                ],
              ),
              FakeBookingApi.quotation(id: 7, status: QuotationStatus.approved),
            ],
          ),
        ],
      );
      await pumpTall(tester, role: UserRole.customer, bookings: bookings);
      await openBooking(tester);

      expect(find.text('৳5,100 quoted'), findsOneWidget);
      await tapDown(tester, find.byKey(const Key('quote-decline')));
      expect(find.text('Decline the extra work?'), findsOneWidget);
      await tapDown(tester, find.byKey(const Key('reason-confirm')));

      expect(bookings.bookings.single.status, BookingStatus.approved);
      expect(find.text('৳5,000 quoted'), findsOneWidget); // back to the approved price
    });
  });
}
