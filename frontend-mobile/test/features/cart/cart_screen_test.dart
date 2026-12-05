import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:mocktail/mocktail.dart';
import 'package:toko_mart/core/constants/app_strings.dart';
import 'package:toko_mart/core/theme/app_theme.dart';
import 'package:toko_mart/features/cart/data/cart_remote_datasource.dart';
import 'package:toko_mart/features/cart/domain/entities/cart_item_entity.dart';
import 'package:toko_mart/features/cart/presentation/bloc/cart_bloc.dart';
import 'package:toko_mart/features/cart/presentation/screens/cart_screen.dart';
import 'package:toko_mart/keys.dart';

import '../../support/load_app_fonts.dart';
import '../../support/shop_fixtures.dart';

class MockCartRemote extends Mock implements CartRemoteDataSource {}

// The mobile cart screen (REQ-CART-05; TC-079, TC-080, and the screen side of TC-614). The real CartBloc
// runs against a small fake server that remembers what was synced, so selection, the reload before
// checkout and the navigation behave as in the app.
void main() {
  late MockCartRemote remote;
  late CartBloc bloc;
  late List<CartItemEntity> server;
  Object? checkoutExtra;

  setUpAll(() async {
    registerFallbackValue(<CartItemEntity>[]);
    await loadAppFonts();
  });

  setUp(() {
    remote = MockCartRemote();
    server = [];
    checkoutExtra = null;
    when(() => remote.getCart()).thenAnswer((_) async => server);
    when(() => remote.syncCart(any())).thenAnswer((i) async {
      server = List.of(i.positionalArguments.first as List<CartItemEntity>);
      return server;
    });
  });

  Future<void> pumpCart(WidgetTester tester, List<CartItemEntity> items) async {
    server = items;
    bloc = CartBloc(remote);
    addTearDown(bloc.close);
    // A tall screen, so the whole cart and the checkout bar are on screen without scrolling.
    tester.view.physicalSize = const Size(800, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final router = GoRouter(initialLocation: '/cart', routes: [
      GoRoute(path: '/', builder: (_, __) => const Scaffold(body: Text('Home page'))),
      GoRoute(
        path: '/cart',
        builder: (_, __) => BlocProvider.value(value: bloc, child: const CartScreen()),
      ),
      GoRoute(
        path: '/checkout',
        builder: (_, state) {
          checkoutExtra = state.extra;
          return const Scaffold(body: Text('Checkout page'));
        },
      ),
    ]);
    await tester.pumpWidget(MaterialApp.router(theme: AppTheme.light, routerConfig: router));
    await tester.pumpAndSettle();
  }

  // The order the checkboxes appear in: for each seller, its header box, then one box per line.
  Finder box(int index) => find.byType(Checkbox).at(index);
  bool? boxValue(WidgetTester tester, int index) => tester.widget<Checkbox>(box(index)).value;
  Future<void> tapBox(WidgetTester tester, int index) async {
    await tester.tap(box(index));
    await tester.pumpAndSettle();
  }

  ElevatedButton checkoutButton(WidgetTester tester) =>
      tester.widget<ElevatedButton>(find.byKey(keys.cart.checkoutButton));

  /// The value in a summary row. The last row with that label is the overall Order Summary
  /// (a multi-seller cart also has one small card per seller above it).
  String summary(WidgetTester tester, String label) {
    final row = find.ancestor(of: find.text(label).last, matching: find.byType(Row)).first;
    return tester.widgetList<Text>(find.descendant(of: row, matching: find.byType(Text))).last.data!;
  }

  // Seller one: a ($10 x1) and b ($20 x2). Seller two: c ($30 x1).
  CartItemEntity a() => cartLine(p: product(id: 'a', name: 'Alpha', price: 10, stock: 5, shippingFee: 'free'));
  CartItemEntity b() =>
      cartLine(p: product(id: 'b', name: 'Bravo', price: 20, stock: 5, shippingFee: 'free'), quantity: 2);
  CartItemEntity c() => cartLine(
      p: product(id: 'c', name: 'Charlie', price: 30, stock: 5, sellerId: 's2', sellerName: 'Shop Two', shippingFee: 'free'));

  // One product in two variants: two lines, one product id.
  List<CartItemEntity> twoVariantsOfA() => [
        cartLine(p: product(id: 'a', stock: 0, shippingFee: 'free'), v: variant(size: 'M', stock: 3)),
        cartLine(p: product(id: 'a', stock: 0, shippingFee: 'free'), v: variant(size: 'L', stock: 3)),
      ];

  group('checkout needs a selection (TC-079)', () {
    testWidgets('every line starts selected, and the checkout button is on', (tester) async {
      await pumpCart(tester, [a(), b()]);

      expect([boxValue(tester, 1), boxValue(tester, 2)], [true, true]);
      expect(find.text('2 items selected'), findsOneWidget);
      expect(checkoutButton(tester).onPressed, isNotNull);
      expect(find.text(AppStrings.checkout), findsOneWidget);
    });

    testWidgets('unchecking every line turns the button off and shows "Select items"', (tester) async {
      await pumpCart(tester, [a(), b()]);

      await tapBox(tester, 1);
      await tapBox(tester, 2);

      expect(find.text('0 items selected'), findsOneWidget);
      expect(checkoutButton(tester).onPressed, isNull);
      expect(find.text(AppStrings.selectItems), findsOneWidget);
    });

    testWidgets('pressing the disabled button goes nowhere', (tester) async {
      await pumpCart(tester, [a()]);
      await tapBox(tester, 1);

      await tester.tap(find.byKey(keys.cart.checkoutButton), warnIfMissed: false);
      await tester.pumpAndSettle();

      expect(find.text('Checkout page'), findsNothing);
      expect(checkoutExtra, isNull);
      expect(find.text(AppStrings.selectItems), findsOneWidget);
    });

    testWidgets('one line left selected keeps the button on, and the count says 1 item', (tester) async {
      await pumpCart(tester, [a(), b()]);

      await tapBox(tester, 1);

      expect(find.text('1 item selected'), findsOneWidget);
      expect(checkoutButton(tester).onPressed, isNotNull);
    });

    testWidgets('checking a line again turns the button back on', (tester) async {
      await pumpCart(tester, [a()]);
      await tapBox(tester, 1);
      expect(checkoutButton(tester).onPressed, isNull);

      await tapBox(tester, 1);

      expect(checkoutButton(tester).onPressed, isNotNull);
    });

    testWidgets('a line the server holds as unchecked starts unchecked (selection follows the account)',
        (tester) async {
      await pumpCart(tester, [a(), cartLine(p: product(id: 'b', price: 20), isSelected: false)]);

      expect([boxValue(tester, 1), boxValue(tester, 2)], [true, false]);
      expect(find.text('1 item selected'), findsOneWidget);
    });

    // Fixed 2026-11-30: the screen kept its selection by product id while the bloc keeps it per line, so
    // unchecking one variant of a product snapped back. The selection is now by line key (CartItemEntity.lineKey).
    testWidgets('one variant of a product can be unchecked while the other stays checked', (tester) async {
      await pumpCart(tester, twoVariantsOfA());

      await tapBox(tester, 1); // the Size: M line

      expect([boxValue(tester, 1), boxValue(tester, 2)], [false, true]);
      expect(find.text('1 item selected'), findsOneWidget);
      expect(server.map((i) => i.isSelected), [false, true]);
    });

    testWidgets('the seller box covers both variants, and unchecking one variant puts it in between', (tester) async {
      await pumpCart(tester, twoVariantsOfA());

      await tapBox(tester, 2); // the Size: L line
      expect(boxValue(tester, 0), isNull);

      await tapBox(tester, 0); // from in-between: check everything
      expect([boxValue(tester, 1), boxValue(tester, 2)], [true, true]);
    });

    testWidgets('a plain line and a variant line of the same product are selected separately', (tester) async {
      await pumpCart(tester, [
        cartLine(p: product(id: 'a', stock: 5, shippingFee: 'free')),
        cartLine(p: product(id: 'a', stock: 0, shippingFee: 'free'), v: variant(size: 'M', stock: 3)),
      ]);

      await tapBox(tester, 1); // the plain line

      expect([boxValue(tester, 1), boxValue(tester, 2)], [false, true]);
    });

    testWidgets('the selection is saved to the server, so another device sees it', (tester) async {
      await pumpCart(tester, [a(), b()]);

      await tapBox(tester, 2);

      expect(server.map((i) => (i.product.id, i.isSelected)), [('a', true), ('b', false)]);
    });
  });

  group('select all for a seller (TC-080)', () {
    testWidgets('the seller box is checked when every line of that seller is', (tester) async {
      await pumpCart(tester, [a(), b(), c()]);

      expect(boxValue(tester, 0), isTrue); // Shop One: a, b
      expect(boxValue(tester, 3), isTrue); // Shop Two: c
    });

    testWidgets('it shows the in-between state when only some lines are checked', (tester) async {
      await pumpCart(tester, [a(), b()]);

      await tapBox(tester, 2);

      expect(boxValue(tester, 0), isNull);
    });

    testWidgets('tapping it unchecks every line of that seller and leaves the other seller alone', (tester) async {
      await pumpCart(tester, [a(), b(), c()]);

      await tapBox(tester, 0);

      expect([boxValue(tester, 0), boxValue(tester, 1), boxValue(tester, 2)], [false, false, false]);
      expect([boxValue(tester, 3), boxValue(tester, 4)], [true, true]);
      expect(find.text('1 item selected'), findsOneWidget);
    });

    testWidgets('tapping it from the in-between state checks every line, and again unchecks them', (tester) async {
      await pumpCart(tester, [a(), b()]);
      await tapBox(tester, 2);

      await tapBox(tester, 0);
      expect([boxValue(tester, 0), boxValue(tester, 1), boxValue(tester, 2)], [true, true, true]);

      await tapBox(tester, 0);
      expect([boxValue(tester, 0), boxValue(tester, 1), boxValue(tester, 2)], [false, false, false]);
    });

    testWidgets('checking the last unchecked line turns the seller box on', (tester) async {
      await pumpCart(tester, [a(), b()]);
      await tapBox(tester, 0);
      expect(boxValue(tester, 0), isFalse);

      await tapBox(tester, 1);
      await tapBox(tester, 2);

      expect(boxValue(tester, 0), isTrue);
    });
  });

  group('the summary counts only what is selected (TC-080)', () {
    testWidgets('all selected: amount, tax at 8%, free shipping and the total', (tester) async {
      await pumpCart(tester, [a(), b()]); // 10 + 2 x 20

      expect(summary(tester, AppStrings.orderAmount), '\$50.00');
      expect(summary(tester, AppStrings.taxLabel), '\$4.00');
      expect(summary(tester, AppStrings.shipping), AppStrings.freeShipping);
      expect(summary(tester, AppStrings.totalPayment), '\$54.00');
    });

    testWidgets('unchecking a line takes it out of every figure', (tester) async {
      await pumpCart(tester, [a(), b()]);

      await tapBox(tester, 2); // b: 2 x 20

      expect(summary(tester, AppStrings.orderAmount), '\$10.00');
      expect(summary(tester, AppStrings.taxLabel), '\$0.80');
      expect(summary(tester, AppStrings.totalPayment), '\$10.80');
    });

    testWidgets('nothing selected: the amount is 0', (tester) async {
      await pumpCart(tester, [a(), b()]);

      await tapBox(tester, 0);

      expect(summary(tester, AppStrings.orderAmount), '\$0.00');
    });

    testWidgets('the overall total adds every selected seller', (tester) async {
      await pumpCart(tester, [a(), b(), c()]); // 50 + 30

      expect(summary(tester, AppStrings.orderAmount), '\$80.00');
      expect(summary(tester, AppStrings.totalPayment), '\$86.40'); // 80 + 6.40 tax
    });

    // Fixed 2026-11-30: a product can have no shippingFee and the backend then charges the default $9.99. The
    // cart marked that shipping as unknown, but the overall summary added only the known fees and printed
    // "FREE". It now says "At checkout" and marks the total as excluding shipping.
    testWidgets('a seller with no shipping set shows "At checkout" and marks the total as excluding shipping',
        (tester) async {
      await pumpCart(tester, [cartLine(p: product(id: 'a', price: 10))]);

      expect(summary(tester, AppStrings.shipping), 'At checkout');
      expect(find.text('Total Payment*'), findsOneWidget);
      expect(find.textContaining('Excl. shipping'), findsOneWidget);
      expect(summary(tester, 'Total Payment*'), '\$10.80');
    });

    testWidgets('when every seller has shipping set there is no asterisk and no footnote', (tester) async {
      await pumpCart(tester, [a()]);

      expect(find.text('Total Payment*'), findsNothing);
      expect(find.textContaining('Excl. shipping'), findsNothing);
    });

    testWidgets('one seller with no shipping set is enough: "At checkout", and the total keeps the known fees',
        (tester) async {
      // Seller one ships free; seller two has not set shipping.
      await pumpCart(tester, [a(), cartLine(p: product(id: 'c', price: 30, sellerId: 's2', sellerName: 'Shop Two'))]);

      expect(summary(tester, AppStrings.shipping), 'At checkout');
      expect(summary(tester, 'Total Payment*'), '\$43.20'); // 10 + 30, plus 8% tax, no shipping yet
    });

    testWidgets('unchecking the seller whose shipping is unknown brings back the plain total', (tester) async {
      await pumpCart(tester, [a(), cartLine(p: product(id: 'c', price: 30, sellerId: 's2', sellerName: 'Shop Two'))]);

      await tapBox(tester, 2); // seller two's box

      expect(summary(tester, AppStrings.shipping), AppStrings.freeShipping);
      expect(find.text('Total Payment*'), findsNothing);
    });
  });

  group('going to checkout (REQ-CART-05)', () {
    testWidgets('sends only the selected products to the checkout page', (tester) async {
      await pumpCart(tester, [a(), b(), c()]);
      await tapBox(tester, 2); // uncheck b

      await tester.tap(find.byKey(keys.cart.checkoutButton));
      await tester.pumpAndSettle();

      expect(find.text('Checkout page'), findsOneWidget);
      final extra = checkoutExtra! as Map;
      expect(extra['selected'], {'a', 'c'});
      expect(extra['deliverySelections'], isEmpty);
      expect(extra['voucherSelections'], isEmpty);
    });

    testWidgets('sends the key of the checked variant line only, not the whole product', (tester) async {
      await pumpCart(tester, twoVariantsOfA());
      await tapBox(tester, 1); // uncheck Size: M

      await tester.tap(find.byKey(keys.cart.checkoutButton));
      await tester.pumpAndSettle();

      expect((checkoutExtra! as Map)['selected'], {'a|Size: L'});
    });

    testWidgets('reloads the cart first, so a line the server dropped is not sent', (tester) async {
      await pumpCart(tester, [a(), b()]);

      server = [a()]; // b was removed on another device

      await tester.tap(find.byKey(keys.cart.checkoutButton));
      await tester.pumpAndSettle();

      expect((checkoutExtra! as Map)['selected'], {'a'});
    });

    testWidgets('does not go to checkout when the reloaded cart is empty', (tester) async {
      await pumpCart(tester, [a()]);

      server = [];

      await tester.tap(find.byKey(keys.cart.checkoutButton));
      await tester.pumpAndSettle();

      expect(find.text('Checkout page'), findsNothing);
      expect(find.text(AppStrings.emptyCart), findsOneWidget);
    });
  });

  group('the quantity buttons stop at the stock (TC-614, screen side)', () {
    testWidgets('plus adds one while there is stock left', (tester) async {
      await pumpCart(tester, [cartLine(p: product(id: 'a', stock: 3, shippingFee: 'free'), quantity: 1)]);

      await tester.tap(find.byIcon(Icons.add));
      await tester.pumpAndSettle();

      expect(bloc.state.items.single.quantity, 2);
      expect(find.text('2'), findsOneWidget);
    });

    testWidgets('plus does nothing at the stock limit', (tester) async {
      await pumpCart(tester, [cartLine(p: product(id: 'a', stock: 3, shippingFee: 'free'), quantity: 3)]);

      await tester.tap(find.byIcon(Icons.add));
      await tester.pumpAndSettle();

      expect(bloc.state.items.single.quantity, 3);
      expect(find.text('3'), findsOneWidget);
    });

    testWidgets('minus on a quantity of 1 removes the line and shows the empty cart', (tester) async {
      await pumpCart(tester, [cartLine(p: product(id: 'a', shippingFee: 'free'), quantity: 1)]);

      await tester.tap(find.byIcon(Icons.remove));
      await tester.pumpAndSettle();

      expect(bloc.state.items, isEmpty);
      expect(find.text(AppStrings.emptyCart), findsOneWidget);
    });
  });

  group('the empty cart', () {
    testWidgets('says so and offers a way back to the products', (tester) async {
      await pumpCart(tester, []);

      expect(find.text(AppStrings.emptyCart), findsOneWidget);
      expect(find.byKey(keys.cart.checkoutButton), findsNothing);

      await tester.tap(find.text(AppStrings.browseProducts));
      await tester.pumpAndSettle();

      expect(find.text('Home page'), findsOneWidget);
    });
  });
}
