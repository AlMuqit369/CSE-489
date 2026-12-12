import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import 'screens/auth/sign_in_screen.dart';
import 'screens/main_shell.dart';
import 'services/admin_api.dart';
import 'services/api_client.dart';
import 'services/auth_api.dart';
import 'services/garage_api.dart';
import 'services/token_storage.dart';
import 'services/vehicle_api.dart';
import 'services/booking_api.dart';
import 'services/chat_api.dart';
import 'services/order_api.dart';
import 'services/roadside_api.dart';
import 'services/inventory_api.dart';
import 'services/links.dart';
import 'services/location_service.dart';
import 'services/photo_picker.dart';
import 'services/product_api.dart';
import 'state/admin_changes.dart';
import 'state/auth_controller.dart';
import 'state/bookings_controller.dart';
import 'state/cart_controller.dart';
import 'state/chat_controller.dart';
import 'state/orders_controller.dart';
import 'state/roadside_controller.dart';
import 'state/inventory_controller.dart';
import 'state/vehicles_controller.dart';
import 'theme/app_theme.dart';
import 'widgets/auth_shell.dart';
import 'widgets/shop_map.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();

  final client = ApiClient();
  final auth = AuthController(api: HttpAuthApi(client), storage: SecureTokenStorage());

  // Every API call sends the signed-in user's token; a rejected token signs out.
  client
    ..tokenProvider = (() => auth.token)
    ..onUnauthorized = auth.logout;

  // A garage owner's chosen branch belongs to their session only.
  int? userId;
  auth.addListener(() {
    if (auth.user?.id != userId) {
      userId = auth.user?.id;
      client.garageId = null;
    }
  });

  auth.restoreSession();

  runApp(SmartVehicleApp(
    auth: auth,
    vehicleApi: HttpVehicleApi(client),
    garageApi: HttpGarageApi(client),
    bookingApi: HttpBookingApi(client),
    adminApi: HttpAdminApi(client),
    inventoryApi: HttpInventoryApi(client),
    productApi: HttpProductApi(client),
    chatApi: HttpChatApi(client),
    orderApi: HttpOrderApi(client),
    roadsideApi: HttpRoadsideApi(client),
  ));
}

class SmartVehicleApp extends StatelessWidget {
  SmartVehicleApp({
    super.key,
    required this.auth,
    required this.vehicleApi,
    required this.garageApi,
    required this.bookingApi,
    required this.adminApi,
    required this.inventoryApi,
    required this.productApi,
    required this.chatApi,
    required this.orderApi,
    required this.roadsideApi,
    this.roadsideSettings = const RoadsideSettings(),
    this.chatSettings = const ChatSettings(),
    LocationService? location,
    Links? links,
    PhotoPicker? photoPicker,
    this.mapSettings = const MapSettings(),
  }) : location = location ?? _defaultLocation,
       links = links ?? _defaultLinks,
       photoPicker = photoPicker ?? _defaultPhotoPicker;

  static final _defaultLocation = DeviceLocationService();
  static final _defaultLinks = DeviceLinks();
  static final _defaultPhotoPicker = DevicePhotoPicker();

  final AuthController auth;
  final VehicleApi vehicleApi;
  final GarageApi garageApi;
  final BookingApi bookingApi;
  final AdminApi adminApi;
  final InventoryApi inventoryApi;
  final ProductApi productApi;
  final ChatApi chatApi;
  final OrderApi orderApi;
  final RoadsideApi roadsideApi;
  final RoadsideSettings roadsideSettings;
  final ChatSettings chatSettings;
  final PhotoPicker photoPicker;
  final LocationService location;
  final Links links;
  final MapSettings mapSettings;

  @override
  Widget build(BuildContext context) {
    return MultiProvider(
      providers: [
        ChangeNotifierProvider<AuthController>.value(value: auth),
        Provider<LocationService>.value(value: location),
        Provider<Links>.value(value: links),
        Provider<MapSettings>.value(value: mapSettings),
        Provider<PhotoPicker>.value(value: photoPicker),
        Provider<ProductApi>.value(value: productApi),
        Provider<ChatSettings>.value(value: chatSettings),
        Provider<ChatApi>.value(value: chatApi),
        Provider<OrderApi>.value(value: orderApi),
        Provider<RoadsideApi>.value(value: roadsideApi),
        Provider<RoadsideSettings>.value(value: roadsideSettings),
        ChangeNotifierProxyProvider<AuthController, RoadsideController>(
          create: (_) => RoadsideController(roadsideApi, roadsideSettings),
          update: (_, auth, controller) => controller!..bindUser(auth.user),
        ),
        ChangeNotifierProxyProvider<AuthController, CartController>(
          create: (_) => CartController(),
          update: (_, auth, cart) => cart!..bindUser(auth.user),
        ),
        ChangeNotifierProxyProvider<AuthController, OrdersController>(
          create: (_) => OrdersController(orderApi),
          update: (_, auth, controller) => controller!..bindUser(auth.user),
        ),
        ChangeNotifierProxyProvider<AuthController, ChatController>(
          create: (_) => ChatController(chatApi, chatSettings),
          update: (_, auth, controller) => controller!..bindUser(auth.user),
        ),
        Provider<VehicleApi>.value(value: vehicleApi),
        Provider<GarageApi>.value(value: garageApi),
        // Above MaterialApp so pushed pages (e.g. the vehicle form) can use it.
        ChangeNotifierProxyProvider<AuthController, VehiclesController>(
          create: (_) => VehiclesController(vehicleApi),
          update: (_, auth, controller) => controller!..bindUser(auth.user),
        ),
        Provider<BookingApi>.value(value: bookingApi),
        ChangeNotifierProxyProvider<AuthController, BookingsController>(
          create: (_) => BookingsController(bookingApi),
          update: (_, auth, controller) => controller!..bindUser(auth.user),
        ),
        Provider<AdminApi>.value(value: adminApi),
        ChangeNotifierProvider(create: (_) => AdminChanges()),
        Provider<InventoryApi>.value(value: inventoryApi),
        ChangeNotifierProxyProvider<AuthController, InventoryController>(
          create: (_) => InventoryController(inventoryApi),
          update: (_, auth, controller) => controller!..bindUser(auth.user),
        ),
      ],
      child: MaterialApp(
        title: 'Smart Vehicle Service',
        debugShowCheckedModeBanner: false,
        theme: AppTheme.light(),
        home: const AuthGate(),
      ),
    );
  }
}

/// Shows the right screen for the current sign-in state.
class AuthGate extends StatelessWidget {
  const AuthGate({super.key});

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthController>();
    final user = auth.user;
    return switch (auth.status) {
      AuthStatus.unknown => const _SplashScreen(),
      // Keyed by user so switching accounts starts with fresh tabs and data.
      AuthStatus.authenticated when user != null => MainShell(key: ValueKey(user.id), user: user),
      _ => const SignInScreen(),
    };
  }
}

class _SplashScreen extends StatelessWidget {
  const _SplashScreen();

  @override
  Widget build(BuildContext context) {
    return const Scaffold(
      body: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            BrandBadge(size: 72),
            SizedBox(height: 24),
            CircularProgressIndicator(),
          ],
        ),
      ),
    );
  }
}
