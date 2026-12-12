import 'package:bloc_test/bloc_test.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:mocktail/mocktail.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:toko_mart/core/theme/app_theme.dart';
import 'package:toko_mart/features/auth/domain/entities/user_entity.dart';
import 'package:toko_mart/features/auth/presentation/bloc/auth_bloc.dart';
import 'package:toko_mart/features/auth/presentation/bloc/auth_event.dart';
import 'package:toko_mart/features/auth/presentation/bloc/auth_state.dart';
import 'package:toko_mart/features/cart/data/cart_remote_datasource.dart';
import 'package:toko_mart/features/cart/domain/entities/cart_item_entity.dart';
import 'package:toko_mart/features/cart/presentation/bloc/cart_bloc.dart';
import 'package:toko_mart/features/cart/presentation/bloc/cart_event.dart';
import 'package:toko_mart/features/orders/presentation/bloc/order_bloc.dart';
import 'package:toko_mart/features/orders/presentation/bloc/order_event.dart';
import 'package:toko_mart/features/orders/presentation/bloc/order_state.dart';
import 'package:toko_mart/features/orders/presentation/screens/checkout_screen.dart';
import 'package:toko_mart/keys.dart';

import '../../support/load_app_fonts.dart';
import '../../support/shop_fixtures.dart';

class MockCartRemote extends Mock implements CartRemoteDataSource {}

class MockAuthBloc extends MockBloc<AuthEvent, AuthState> implements AuthBloc {}

class MockOrderBloc extends MockBloc<OrderEvent, OrderState> implements OrderBloc {}

SavedAddressEntity saved(String id, {String label = 'Home', String street = '12 Rizal St', bool isDefault = false}) =>
    SavedAddressEntity(
      id: id,
      label: label,
      street: street,
      city: 'Manila',
      state: 'NCR',
      zipCode: '1000',
      country: 'PH',
      isDefault: isDefault,
    );

// The delivery address on the mobile checkout screen (REQ-PRF-04; TC-172, checkout side): a new address can be
// typed in and, with the "Save this address to my profile" switch on, is saved when the order is placed. With the
// switch off nothing is saved. The saved list on the profile screen is in test/features/profile/saved_addresses_test.dart.
// Orders here are Cash on Delivery, which is placed on this screen; a card order carries on to the payment screen.
void main() {
  late MockCartRemote remote;
  late MockAuthBloc auth;
  late MockOrderBloc orders;
  late List<AuthEvent> authEvents;
  late List<OrderEvent> orderEvents;

  setUpAll(() async {
    registerFallbackValue(<CartItemEntity>[]);
    registerFallbackValue(AuthCheckRequested());
    registerFallbackValue(OrdersLoadRequested('u1'));
    await loadAppFonts();
  });

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    remote = MockCartRemote();
    auth = MockAuthBloc();
    orders = MockOrderBloc();
    authEvents = [];
    orderEvents = [];
    when(() => remote.getCart()).thenAnswer((_) async => [
          cartLine(p: product(id: 'a', name: 'Alpha', price: 10, stock: 5, shippingFee: 'free'), quantity: 2),
        ]);
    when(() => remote.syncCart(any())).thenAnswer((i) async => i.positionalArguments.first as List<CartItemEntity>);
    when(() => auth.add(any())).thenAnswer((i) => authEvents.add(i.positionalArguments.first as AuthEvent));
    when(() => orders.add(any())).thenAnswer((i) => orderEvents.add(i.positionalArguments.first as OrderEvent));
    when(() => orders.state).thenReturn(const OrderState());
  });

  Future<void> openCheckout(WidgetTester tester, {List<SavedAddressEntity> addresses = const []}) async {
    final cart = CartBloc(remote);
    addTearDown(cart.close);
    cart.add(CartLoadRequested());
    whenListen(auth, const Stream<AuthState>.empty(),
        initialState: AuthState(
            status: AuthStatus.authenticated, user: user().copyWith(savedAddresses: addresses)));

    tester.view.physicalSize = const Size(800, 2600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final router = GoRouter(initialLocation: '/checkout', routes: [
      GoRoute(path: '/', builder: (_, __) => const Scaffold(body: Text('Home page'))),
      GoRoute(path: '/orders', builder: (_, __) => const Scaffold(body: Text('Orders page'))),
      GoRoute(path: '/checkout', builder: (_, __) => const CheckoutScreen()),
    ]);
    await tester.pumpWidget(MultiBlocProvider(
      providers: [
        BlocProvider<CartBloc>.value(value: cart),
        BlocProvider<AuthBloc>.value(value: auth),
        BlocProvider<OrderBloc>.value(value: orders),
      ],
      child: MaterialApp.router(theme: AppTheme.light, routerConfig: router),
    ));
    await tester.pumpAndSettle();
  }

  Finder field(Key key) => find.descendant(of: find.byKey(key), matching: find.byType(EditableText));
  String fieldText(WidgetTester tester, Key key) => tester.widget<EditableText>(field(key)).controller.text;
  Finder saveToggle() => find.byKey(keys.orders.checkoutSaveAddressToggle);
  Finder checkMark() => find.descendant(of: saveToggle(), matching: find.byIcon(Icons.check_rounded));

  Future<void> fillNewAddress(WidgetTester tester,
      {String street = ' 5 Mabini St ', String city = 'Cebu', String state = 'Cebu', String zip = '6000'}) async {
    await tester.enterText(field(keys.orders.checkoutStreetField), street);
    await tester.enterText(field(keys.orders.checkoutCityField), city);
    await tester.enterText(field(keys.orders.checkoutStateField), state);
    await tester.enterText(field(keys.orders.checkoutZipField), zip);
    await tester.pump();
  }

  Future<void> chooseCashOnDelivery(WidgetTester tester) async {
    await tester.tap(find.byKey(keys.orders.paymentOption('cash-on-delivery')));
    await tester.pumpAndSettle();
  }

  Future<void> placeOrder(WidgetTester tester) async {
    await tester.ensureVisible(find.byKey(keys.orders.placeOrderButton));
    await tester.tap(find.byKey(keys.orders.placeOrderButton));
    await tester.pumpAndSettle();
  }

  Iterable<AuthAddressAddRequested> addressesSaved() => authEvents.whereType<AuthAddressAddRequested>();
  Iterable<OrderCreateRequested> ordersPlaced() => orderEvents.whereType<OrderCreateRequested>();

  group('with no saved address', () {
    testWidgets('the new-address form is open, and the save switch is off', (tester) async {
      await openCheckout(tester);

      expect(find.byKey(keys.orders.checkoutNewAddressOption), findsOneWidget);
      expect(field(keys.orders.checkoutStreetField), findsOneWidget);
      expect(find.text('Save this address to my profile'), findsOneWidget);
      expect(checkMark(), findsNothing);
    });

    testWidgets('tapping the switch turns it on, and tapping again turns it off', (tester) async {
      await openCheckout(tester);

      await tester.tap(saveToggle());
      await tester.pump();
      expect(checkMark(), findsOneWidget);

      await tester.tap(saveToggle());
      await tester.pump();
      expect(checkMark(), findsNothing);
    });

    testWidgets('switch on: placing the order saves the address once, and places the order with that address',
        (tester) async {
      await openCheckout(tester);
      await fillNewAddress(tester);
      await tester.tap(saveToggle());
      await tester.pump();
      await chooseCashOnDelivery(tester);

      await placeOrder(tester);

      expect(addressesSaved(), hasLength(1));
      expect(addressesSaved().single.data, {
        'street': '5 Mabini St',
        'city': 'Cebu',
        'state': 'Cebu',
        'zipCode': '6000',
        'country': 'PH',
      });
      expect(ordersPlaced(), hasLength(1));
      expect(ordersPlaced().single.orderData['shippingAddress'], {
        'street': '5 Mabini St',
        'city': 'Cebu',
        'state': 'Cebu',
        'zipCode': '6000',
        'country': 'PH',
      });
      expect(ordersPlaced().single.orderData['paymentMethod'], {'type': 'cash-on-delivery'});
    });

    testWidgets('the order names the cart line of each item, and none for a line that has no id', (tester) async {
      when(() => remote.getCart()).thenAnswer((_) async => [
            cartLine(p: product(id: 'a', name: 'Alpha', price: 10, stock: 5, shippingFee: 'free'), quantity: 2, cartLineId: 'line-a'),
            cartLine(p: product(id: 'b', name: 'Beta', price: 10, stock: 5, shippingFee: 'free'), quantity: 1),
          ]);
      await openCheckout(tester);
      await fillNewAddress(tester);
      await chooseCashOnDelivery(tester);

      await placeOrder(tester);

      final items = ordersPlaced().single.orderData['items'] as List;
      expect(items, [
        {'productId': 'a', 'quantity': 2, 'cartLineId': 'line-a'},
        {'productId': 'b', 'quantity': 1},
      ]);
    });

    testWidgets('switch off: the order is placed and nothing is saved', (tester) async {
      await openCheckout(tester);
      await fillNewAddress(tester);
      await chooseCashOnDelivery(tester);

      await placeOrder(tester);

      expect(addressesSaved(), isEmpty);
      expect(ordersPlaced(), hasLength(1));
    });

    testWidgets('switch turned on and then off again: nothing is saved', (tester) async {
      await openCheckout(tester);
      await fillNewAddress(tester);
      await tester.tap(saveToggle());
      await tester.pump();
      await tester.tap(saveToggle());
      await tester.pump();
      await chooseCashOnDelivery(tester);

      await placeOrder(tester);

      expect(addressesSaved(), isEmpty);
      expect(ordersPlaced(), hasLength(1));
    });

    testWidgets('a missing field stops the order, shows "Required", and saves nothing', (tester) async {
      await openCheckout(tester);
      await fillNewAddress(tester, city: '');
      await tester.tap(saveToggle());
      await tester.pump();
      await chooseCashOnDelivery(tester);

      await placeOrder(tester);

      expect(find.text('Required'), findsOneWidget);
      expect(ordersPlaced(), isEmpty);
      expect(addressesSaved(), isEmpty);
    });
  });

  group('with saved addresses', () {
    List<SavedAddressEntity> two() => [
          saved('a1', label: 'Home', street: '12 Rizal St', isDefault: true),
          saved('a2', label: 'Office', street: '8 Ayala Ave'),
        ];

    testWidgets('the default address is listed first with the others, and its details fill the fields', (tester) async {
      await openCheckout(tester, addresses: two());

      expect(find.text('Home'), findsOneWidget);
      expect(find.text('Office'), findsOneWidget);
      expect(find.text('New Address'), findsOneWidget);
      expect(fieldText(tester, keys.orders.checkoutStreetField), '12 Rizal St');
      expect(fieldText(tester, keys.orders.checkoutCityField), 'Manila');
      expect(fieldText(tester, keys.orders.checkoutZipField), '1000');
    });

    testWidgets('placing the order with a saved address uses it and does not save anything', (tester) async {
      await openCheckout(tester, addresses: two());
      await chooseCashOnDelivery(tester);

      await placeOrder(tester);

      expect(addressesSaved(), isEmpty);
      expect(ordersPlaced().single.orderData['shippingAddress'], {
        'street': '12 Rizal St',
        'city': 'Manila',
        'state': 'NCR',
        'zipCode': '1000',
        'country': 'PH',
      });
    });

    testWidgets('choosing the other saved address sends that one', (tester) async {
      await openCheckout(tester, addresses: two());
      await tester.tap(find.text('Office'));
      await tester.pumpAndSettle();
      await chooseCashOnDelivery(tester);

      await placeOrder(tester);

      expect((ordersPlaced().single.orderData['shippingAddress'] as Map)['street'], '8 Ayala Ave');
    });

    testWidgets('New Address opens an empty form, with the switch off', (tester) async {
      await openCheckout(tester, addresses: two());

      await tester.tap(find.byKey(keys.orders.checkoutNewAddressOption));
      await tester.pumpAndSettle();

      expect(fieldText(tester, keys.orders.checkoutStreetField), isEmpty);
      expect(fieldText(tester, keys.orders.checkoutCityField), isEmpty);
      expect(checkMark(), findsNothing);
    });

    testWidgets('typed a new address and switched on, then went back to a saved one: nothing is saved',
        (tester) async {
      await openCheckout(tester, addresses: two());
      await tester.tap(find.byKey(keys.orders.checkoutNewAddressOption));
      await tester.pumpAndSettle();
      await fillNewAddress(tester);
      await tester.tap(saveToggle());
      await tester.pump();
      await tester.tap(find.text('Office'));
      await tester.pumpAndSettle();
      await chooseCashOnDelivery(tester);

      await placeOrder(tester);

      expect(addressesSaved(), isEmpty);
      expect((ordersPlaced().single.orderData['shippingAddress'] as Map)['street'], '8 Ayala Ave');
    });

    testWidgets('after picking a saved address, coming back to New Address shows the switch off again', (tester) async {
      await openCheckout(tester, addresses: two());
      await tester.tap(find.byKey(keys.orders.checkoutNewAddressOption));
      await tester.pumpAndSettle();
      await tester.tap(saveToggle());
      await tester.pump();
      expect(checkMark(), findsOneWidget);

      await tester.tap(find.text('Office'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(keys.orders.checkoutNewAddressOption));
      await tester.pumpAndSettle();

      expect(checkMark(), findsNothing);
    });

    testWidgets('a new address with the switch on is saved too, even when saved addresses exist', (tester) async {
      await openCheckout(tester, addresses: two());
      await tester.tap(find.byKey(keys.orders.checkoutNewAddressOption));
      await tester.pumpAndSettle();
      await fillNewAddress(tester);
      await tester.tap(saveToggle());
      await tester.pump();
      await chooseCashOnDelivery(tester);

      await placeOrder(tester);

      expect(addressesSaved(), hasLength(1));
      expect(addressesSaved().single.data['street'], '5 Mabini St');
    });
  });
}
