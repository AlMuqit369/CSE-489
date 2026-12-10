import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:smart_vehicle_service/models/app_user.dart';
import 'package:smart_vehicle_service/models/booking.dart';
import 'package:smart_vehicle_service/models/invoice.dart';
import 'package:smart_vehicle_service/models/quotation.dart';

import 'fakes.dart';
import 'features_test.dart' show pumpSignedIn, tap;
import 'quotation_test.dart' show tapDown;

/// Signs in on a very tall screen so whole pages are built.
Future<void> _pump(WidgetTester tester, UserRole role, FakeBookingApi bookings) async {
  await pumpSignedIn(tester, role: role, bookings: bookings);
  tester.view.physicalSize = const Size(1080, 9000);
  await tester.pumpAndSettle();
}

Future<void> _open(WidgetTester tester) async {
  await tap(tester, find.text('Bookings'));
  await tap(tester, find.textContaining('Upcoming').first);
  await tap(tester, find.text('Oil & filter change'));
}

Invoice _unpaid() => FakeBookingApi.invoiceFor(FakeBookingApi.brakeJob);

void main() {
  group('Garage owner', () {
    testWidgets('issues the invoice from the approved quotation, with a discount', (tester) async {
      final bookings = FakeBookingApi(
        role: 'garage_owner',
        bookings: [
          FakeBookingApi.sample(
            status: BookingStatus.completed,
            role: 'garage_owner',
            quotations: [FakeBookingApi.quotation(status: QuotationStatus.approved, taxPercent: 5)],
          ),
        ],
      );
      await _pump(tester, UserRole.garageOwner, bookings);
      await _open(tester);

      expect(find.text('Send the invoice to the customer'), findsOneWidget);
      expect(find.byKey(const Key('booking-action-delivered')), findsNothing); // not before payment
      await tapDown(tester, find.byKey(const Key('invoice-create')));

      expect(find.textContaining('Copied from the quotation'), findsOneWidget);
      expect(find.text('Front brake pads'), findsOneWidget);
      expect(find.text('Issue ৳5,250 invoice'), findsOneWidget); // 5,000 + 5% VAT

      await tester.enterText(find.byKey(const Key('invoice-discount')), '9000');
      await tester.pumpAndSettle();
      await tapDown(tester, find.byKey(const Key('invoice-issue')));
      expect(find.text('More than the subtotal'), findsOneWidget);

      await tester.enterText(find.byKey(const Key('invoice-discount')), '500');
      await tester.enterText(find.byKey(const Key('invoice-warranty')), '61');
      await tester.enterText(find.byKey(const Key('invoice-notes')), 'Keep the old pads');
      await tester.pumpAndSettle();
      await tapDown(tester, find.byKey(const Key('invoice-issue')));
      expect(find.text('Enter 0 – 60 months.'), findsOneWidget);
      await tester.enterText(find.byKey(const Key('invoice-warranty')), '6');
      await tester.pumpAndSettle();
      expect(find.text('Issue ৳4,725 invoice'), findsOneWidget); // (5,000 - 500) + 5%
      await tapDown(tester, find.byKey(const Key('invoice-issue')));

      expect(bookings.lastInvoiceInput!.discount, 500);
      expect(bookings.lastInvoiceInput!.warrantyMonths, 6);
      expect(find.text('INV-2026-00001'), findsOneWidget);
      expect(find.text('TOTAL DUE'), findsOneWidget);
      expect(find.byKey(const Key('invoice-due')), findsOneWidget);
      expect(tester.widget<Text>(find.byKey(const Key('invoice-due'))).data, '৳4,725');
      expect(find.text('“Keep the old pads”'), findsOneWidget);
      expect(find.text('6-month warranty'), findsOneWidget);
      expect(find.text('Waiting for ৳4,725 from the customer'), findsOneWidget);
      expect(find.byKey(const Key('invoice-create')), findsNothing);
    });

    testWidgets('records a part-payment, then the rest by bKash', (tester) async {
      final bookings = FakeBookingApi(
        role: 'garage_owner',
        bookings: [FakeBookingApi.sample(status: BookingStatus.readyForPickup, role: 'garage_owner', invoice: _unpaid())],
      );
      await _pump(tester, UserRole.garageOwner, bookings);
      await _open(tester);

      await tapDown(tester, find.byKey(const Key('payment-record')));
      expect(find.text('৳5,250 still owed.'), findsOneWidget);
      await tester.enterText(find.byKey(const Key('payment-amount')), '9000');
      await tap(tester, find.byKey(const Key('payment-save')));
      expect(find.text('More than the ৳5,250 owed.'), findsOneWidget);
      await tester.enterText(find.byKey(const Key('payment-amount')), '2000');
      await tap(tester, find.byKey(const Key('payment-save')));

      expect(find.text('৳2,000 recorded. ৳3,250 still owed.'), findsOneWidget);
      expect(find.text('Part paid'), findsOneWidget);
      expect(find.text('Cash at the garage'), findsOneWidget);
      expect(find.byKey(const Key('invoice-void')), findsNothing); // money was paid

      await tapDown(tester, find.byKey(const Key('payment-record')));
      await tap(tester, find.byKey(const Key('payment-method-mobile_banking')));
      await tap(tester, find.byKey(const Key('payment-save')));
      expect(find.text('Enter the transaction ID.'), findsOneWidget);
      await tester.enterText(find.byKey(const Key('payment-reference')), 'BK8X2Q');
      await tap(tester, find.byKey(const Key('payment-save')));

      expect(find.text('Paid in full. You can now hand the vehicle back.'), findsOneWidget);
      expect(find.text('Receipt'), findsOneWidget);
      expect(find.text('PAID'), findsOneWidget);
      expect(find.textContaining('Ref BK8X2Q'), findsOneWidget);
      expect(find.byKey(const Key('payment-record')), findsNothing);
      await tapDown(tester, find.byKey(const Key('booking-action-delivered')));
      expect(bookings.bookings.single.status, BookingStatus.delivered);
    });

    testWidgets('voids an unpaid invoice and can issue a new one', (tester) async {
      final bookings = FakeBookingApi(
        role: 'garage_owner',
        bookings: [FakeBookingApi.sample(status: BookingStatus.completed, role: 'garage_owner', invoice: _unpaid())],
      );
      await _pump(tester, UserRole.garageOwner, bookings);
      await _open(tester);

      await tapDown(tester, find.byKey(const Key('invoice-void')));
      await tap(tester, find.widgetWithText(FilledButton, 'Void invoice'));
      expect(find.text('Say why the invoice is void.'), findsOneWidget);
      await tester.enterText(find.byType(TextField).last, 'Wrong part price');
      await tap(tester, find.widgetWithText(FilledButton, 'Void invoice'));

      expect(find.text('Invoice voided'), findsOneWidget);
      expect(find.byKey(const Key('invoice-card')), findsNothing);
      expect(find.byKey(const Key('invoice-create')), findsOneWidget);
      expect(find.text('“Invoice INV-2026-00001 voided: Wrong part price”'), findsOneWidget);
    });
  });

  testWidgets('customer pays online: a declined attempt, then success', (tester) async {
    final bookings = FakeBookingApi(
      bookings: [FakeBookingApi.sample(status: BookingStatus.readyForPickup, invoice: _unpaid())],
    );
    await _pump(tester, UserRole.customer, bookings);
    expect(find.text('৳5,250 due'), findsOneWidget); // next appointment on Home
    await _open(tester);

    expect(find.text('Pay ৳5,250 to collect your vehicle'), findsOneWidget);
    expect(find.text('Invoice & payment'), findsOneWidget);
    expect(find.byKey(const Key('payment-record')), findsNothing);

    // Cash at the garage: nothing to pay in the app.
    await tap(tester, find.byKey(const Key('pay-option-atGarage')));
    expect(find.byKey(const Key('pay-at-garage-note')), findsOneWidget);
    expect(find.byKey(const Key('pay-now')), findsNothing);

    await tap(tester, find.byKey(const Key('pay-option-card')));
    await tapDown(tester, find.byKey(const Key('pay-now')));
    expect(find.text('Sandbox payment'), findsOneWidget);
    expect(find.textContaining('no real money moves'), findsOneWidget);
    await tap(tester, find.byKey(const Key('sandbox-fail')));

    expect(find.text('Payment declined. No money was taken; please try again.'), findsOneWidget);
    expect(find.text('Failed'), findsOneWidget);
    expect(bookings.bookings.single.invoice!.status, InvoiceStatus.issued);

    await tapDown(tester, find.byKey(const Key('pay-now')));
    await tap(tester, find.byKey(const Key('sandbox-confirm')));
    expect(find.text('Payment received. Thank you!'), findsOneWidget);
    expect(find.text('Receipt'), findsOneWidget);
    expect(find.text('PAID'), findsOneWidget);
    expect(find.text('Card · online (sandbox)'), findsNWidgets(2)); // the failed and the paid attempt
    expect(find.byKey(const Key('pay-now')), findsNothing);
    expect(bookings.bookings.single.invoice!.status, InvoiceStatus.paid);
  });
}
