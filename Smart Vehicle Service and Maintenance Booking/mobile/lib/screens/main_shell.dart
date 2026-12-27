import 'package:flutter/material.dart';

import '../models/app_user.dart';
import '../widgets/glass.dart';
import 'admin/admin_garages_screen.dart';
import 'admin/admin_services_screen.dart';
import 'admin/admin_users_screen.dart';
import 'bookings/bookings_screen.dart';
import 'garage_owner/my_garage_screen.dart';
import 'garages/find_garage_screen.dart';
import 'home/home_screen.dart';
import 'inventory/inventory_screen.dart';
import 'shop/shop_screen.dart';
import 'vehicles/vehicles_screen.dart';

import '../theme/app_theme.dart';

class _Tab {
  const _Tab(this.label, this.icon, this.selectedIcon, this.screen, [this.shortcut]);

  final String label;
  final IconData icon;
  final IconData selectedIcon;
  final Widget screen;
  final HomeShortcut? shortcut;
}

/// Bottom-navigation shell shown after sign-in. Tabs depend on the role:
/// * Customer: Home, Garages, Shop, Bookings, Vehicles
/// * Garage owner: Home, Bookings, Inventory, My garage
/// * Mechanic: Home, Jobs
/// * Admin: Home (overview), Garages (verification), Users, Services
class MainShell extends StatefulWidget {
  const MainShell({super.key, required this.user});

  final AppUser user;

  @override
  State<MainShell> createState() => _MainShellState();
}

class _MainShellState extends State<MainShell> {
  int _index = 0;
  late final List<_Tab> _tabs;

  @override
  void initState() {
    super.initState();
    final home = HomeScreen(onShortcut: _openShortcut);
    final bookings = BookingsScreen(onFindGarage: () => _openShortcut(HomeShortcut.garages));
    _tabs = switch (widget.user.role) {
      UserRole.customer => [
          _Tab('Home', Icons.home_outlined, Icons.home, home),
          const _Tab('Garages', Icons.search, Icons.manage_search, FindGarageScreen(), HomeShortcut.garages),
          const _Tab('Shop', Icons.shopping_bag_outlined, Icons.shopping_bag, ShopScreen(), HomeShortcut.shop),
          _Tab('Bookings', Icons.event_note_outlined, Icons.event_note, bookings, HomeShortcut.bookings),
          const _Tab('Vehicles', Icons.directions_car_outlined, Icons.directions_car, VehiclesScreen(),
              HomeShortcut.vehicles),
        ],
      UserRole.garageOwner => [
          _Tab('Home', Icons.home_outlined, Icons.home, home),
          _Tab('Bookings', Icons.event_note_outlined, Icons.event_note, bookings, HomeShortcut.bookings),
          const _Tab('Inventory', Icons.inventory_2_outlined, Icons.inventory_2, InventoryScreen(),
              HomeShortcut.inventory),
          const _Tab('My garage', Icons.storefront_outlined, Icons.storefront, MyGarageScreen(),
              HomeShortcut.myGarage),
        ],
      UserRole.mechanic => [
          _Tab('Home', Icons.home_outlined, Icons.home, home),
          _Tab('Jobs', Icons.build_outlined, Icons.build, bookings, HomeShortcut.bookings),
        ],
      UserRole.admin => [
          _Tab('Home', Icons.dashboard_outlined, Icons.dashboard, home),
          const _Tab('Garages', Icons.storefront_outlined, Icons.storefront, AdminGaragesScreen(),
              HomeShortcut.adminGarages),
          const _Tab('Users', Icons.people_outline, Icons.people, AdminUsersScreen()),
          const _Tab('Services', Icons.build_outlined, Icons.build, AdminServicesScreen(), HomeShortcut.adminServices),
        ],
    };
  }

  void _openShortcut(HomeShortcut shortcut) {
    final i = _tabs.indexWhere((t) => t.shortcut == shortcut);
    if (i >= 0) setState(() => _index = i);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      // Pages scroll behind the floating glass bar; see [bottomInset].
      extendBody: true,
      body: Builder(
        builder: (context) {
          final media = MediaQuery.of(context);
          return MediaQuery(
            // Lifts the tabs' floating buttons above the bar as well.
            data: media.copyWith(viewPadding: media.viewPadding.copyWith(bottom: media.padding.bottom)),
            child: IndexedStack(index: _index, children: [for (final t in _tabs) t.screen]),
          );
        },
      ),
      bottomNavigationBar: _tabs.length < 2
          ? null
          : SafeArea(
              top: false,
              minimum: const EdgeInsets.fromLTRB(12, 0, 12, 12),
              child: Frosted(
                radius: BorderRadius.circular(28),
                child: Glass(
                  radius: BorderRadius.circular(28),
                  child: NavigationBar(
                    height: 68,
                    backgroundColor: Colors.transparent,
                    elevation: 0,
                    indicatorColor: AppColors.selected,
                    selectedIndex: _index,
                    onDestinationSelected: (i) => setState(() => _index = i),
                    destinations: [
                      for (final t in _tabs)
                        NavigationDestination(
                          icon: Icon(t.icon),
                          selectedIcon: Icon(t.selectedIcon),
                          label: t.label,
                        ),
                    ],
                  ),
                ),
              ),
            ),
    );
  }
}
