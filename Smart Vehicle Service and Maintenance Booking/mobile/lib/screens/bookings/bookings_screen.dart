import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../models/app_user.dart';
import '../../models/booking.dart';
import '../../state/auth_controller.dart';
import '../../state/bookings_controller.dart';
import '../../theme/app_theme.dart';
import '../../widgets/common.dart';
import 'booking_details_screen.dart';

/// Bookings tab.
/// * Customer: Upcoming / History
/// * Garage owner: Requests / Upcoming / History
class BookingsScreen extends StatelessWidget {
  const BookingsScreen({super.key, this.onFindGarage});

  /// Customer's "Find a garage" shortcut from the empty state.
  final VoidCallback? onFindGarage;

  @override
  Widget build(BuildContext context) {
    final isOwner = context.select<AuthController, bool>((a) => a.user?.role == UserRole.garageOwner);
    final c = context.watch<BookingsController>();

    final tabs = isOwner
        ? [
            ('Requests', c.pending, 'No new requests', 'New booking requests from customers appear here.'),
            ('Upcoming', c.accepted, 'Nothing scheduled', 'Accepted bookings appear here.'),
            ('History', c.history, 'No past bookings', null),
          ]
        : [
            ('Upcoming', c.active, 'No upcoming bookings', 'Find a garage and book a service.'),
            ('History', c.history, 'No past bookings', null),
          ];

    return DefaultTabController(
      length: tabs.length,
      child: Scaffold(
        appBar: AppBar(
          backgroundColor: AppColors.mint,
          title: Text(isOwner ? 'Garage bookings' : 'My bookings'),
          bottom: TabBar(
            tabs: [
              for (final t in tabs)
                Tab(text: t.$2.isEmpty || t.$1 == 'History' ? t.$1 : '${t.$1} (${t.$2.length})'),
            ],
          ),
        ),
        body: !c.hasLoaded && c.isLoading
            ? const Center(child: CircularProgressIndicator())
            : !c.hasLoaded && c.error != null
                ? ListView(children: [
                    EmptyState(icon: Icons.cloud_off_outlined, title: 'Could not load bookings', message: c.error),
                    Center(child: TextButton(onPressed: c.load, child: const Text('Try again'))),
                  ])
                : TabBarView(
                    children: [
                      for (final t in tabs)
                        RefreshIndicator(
                          onRefresh: c.load,
                          child: t.$2.isEmpty
                              ? ListView(children: [
                                  EmptyState(
                                    icon: Icons.event_note_outlined,
                                    title: t.$3,
                                    message: t.$4,
                                    actionLabel: !isOwner && t.$1 == 'Upcoming' && onFindGarage != null
                                        ? 'Find a garage'
                                        : null,
                                    onAction: onFindGarage,
                                  ),
                                ])
                              : ListView.separated(
                                  padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
                                  itemCount: t.$2.length,
                                  separatorBuilder: (_, _) => const SizedBox(height: 12),
                                  itemBuilder: (context, i) => BookingCard(booking: t.$2[i], showCustomer: isOwner),
                                ),
                        ),
                    ],
                  ),
      ),
    );
  }
}

class BookingCard extends StatelessWidget {
  const BookingCard({super.key, required this.booking, this.showCustomer = false});

  final Booking booking;
  final bool showCustomer;

  @override
  Widget build(BuildContext context) {
    final b = booking;
    return AppCard(
      onTap: () => Navigator.of(context).push(
        MaterialPageRoute(builder: (_) => BookingDetailsScreen(bookingId: b.id, initial: b)),
      ),
      child: Row(
        children: [
          Container(
            width: 56,
            padding: const EdgeInsets.symmetric(vertical: 8),
            decoration: BoxDecoration(color: AppColors.mintDeep, borderRadius: BorderRadius.circular(14)),
            child: Column(
              children: [
                Text('${b.start.day}',
                    style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w700, color: AppColors.primaryDark)),
                Text(monthShort(b.start).toUpperCase(),
                    style: const TextStyle(fontSize: 11, color: AppColors.primary)),
              ],
            ),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(b.serviceName, style: Theme.of(context).textTheme.titleMedium),
                Text(
                  showCustomer ? '${b.customerName} · ${b.vehicleName}' : b.garageName,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(color: AppColors.muted),
                ),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 8,
                  runSpacing: 4,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    StatusPill(label: b.status.label, color: b.status.color, icon: b.status.icon),
                    Text(formatTime(b.start), style: const TextStyle(fontSize: 12, color: AppColors.muted)),
                    if (b.quotationTotal != null)
                      Text(
                        '${formatBdt(b.quotationTotal!)} quoted',
                        style: const TextStyle(fontSize: 12, color: AppColors.primaryDark, fontWeight: FontWeight.w600),
                      ),
                  ],
                ),
              ],
            ),
          ),
          const Icon(Icons.chevron_right, color: AppColors.muted),
        ],
      ),
    );
  }
}
