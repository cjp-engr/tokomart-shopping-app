import 'package:bloc_test/bloc_test.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:mocktail/mocktail.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:toko_mart/core/constants/app_strings.dart';
import 'package:toko_mart/core/theme/app_theme.dart';
import 'package:toko_mart/features/auth/presentation/bloc/auth_bloc.dart';
import 'package:toko_mart/features/auth/presentation/bloc/auth_event.dart';
import 'package:toko_mart/features/auth/presentation/bloc/auth_state.dart';
import 'package:toko_mart/features/cart/data/cart_remote_datasource.dart';
import 'package:toko_mart/features/cart/domain/entities/cart_item_entity.dart';
import 'package:toko_mart/features/cart/presentation/bloc/cart_bloc.dart';
import 'package:toko_mart/features/products/domain/entities/product_entity.dart';
import 'package:toko_mart/features/products/domain/repositories/product_repository.dart';
import 'package:toko_mart/features/products/presentation/bloc/product_bloc.dart';
import 'package:toko_mart/features/products/presentation/screens/product_detail_screen.dart';
import 'package:toko_mart/features/wishlist/presentation/bloc/wishlist_bloc.dart';
import 'package:toko_mart/keys.dart';

import '../../support/load_app_fonts.dart';
import '../../support/shop_fixtures.dart';

class MockProductRepository extends Mock implements ProductRepository {}

class MockCartRemote extends Mock implements CartRemoteDataSource {}

class MockAuthBloc extends MockBloc<AuthEvent, AuthState> implements AuthBloc {}

// The variant guard on the mobile product page (REQ-PRC-10; TC-102): a product with options cannot be
// added to the cart until every option is chosen. The real ProductBloc, CartBloc and WishlistBloc run
// against mocked repositories, so "no cart line added" is checked on the real cart state.
void main() {
  late MockProductRepository repo;
  late MockCartRemote remote;
  late CartBloc cart;

  setUpAll(() async {
    registerFallbackValue(<CartItemEntity>[]);
    await loadAppFonts();
  });

  setUp(() {
    // The reviews section reads the saved login from storage and then fails to reach a server.
    SharedPreferences.setMockInitialValues({});
    repo = MockProductRepository();
    remote = MockCartRemote();
    when(() => remote.getCart()).thenAnswer((_) async => []);
    when(() => remote.syncCart(any())).thenAnswer((i) async => i.positionalArguments.first as List<CartItemEntity>);
  });

  // A tee in two sizes and two colours. Medium + Blue is out of stock. The product's own stock is the total
  // of its variants (3 + 0 + 2 + 5), so before a variant is chosen only the guard can switch the buttons off.
  ProductEntity tee() => product(
        id: 'p1',
        name: 'Tee',
        stock: 10,
        variantAttributes: const [
          ProductVariantAttribute(name: 'Size', values: ['M', 'L']),
          ProductVariantAttribute(name: 'Color', values: ['Red', 'Blue']),
        ],
        variants: [
          variant(attributes: {'Size': 'M', 'Color': 'Red'}, price: 30, stock: 3),
          variant(attributes: {'Size': 'M', 'Color': 'Blue'}, price: 30, stock: 0),
          variant(attributes: {'Size': 'L', 'Color': 'Red'}, price: 35, stock: 2),
          variant(attributes: {'Size': 'L', 'Color': 'Blue'}, price: 35, stock: 5),
        ],
      );

  Future<void> pumpDetail(WidgetTester tester, ProductEntity p) async {
    when(() => repo.getProduct(p.id)).thenAnswer((_) async => p);
    final productBloc = ProductBloc(repo);
    cart = CartBloc(remote);
    final wishlist = WishlistBloc();
    final auth = MockAuthBloc();
    whenListen(auth, const Stream<AuthState>.empty(),
        initialState: AuthState(status: AuthStatus.authenticated, user: user()));
    for (final close in [productBloc.close, cart.close, wishlist.close]) {
      addTearDown(close);
    }
    // A tall screen, so the whole page and the bottom bar are on screen without scrolling.
    tester.view.physicalSize = const Size(800, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final router = GoRouter(initialLocation: '/products/${p.id}', routes: [
      GoRoute(path: '/products/:id', builder: (_, s) => ProductDetailScreen(productId: s.pathParameters['id']!)),
      GoRoute(path: '/cart', builder: (_, __) => const Scaffold(body: Text('Cart page'))),
    ]);
    await tester.pumpWidget(MultiBlocProvider(
      providers: [
        BlocProvider<ProductBloc>.value(value: productBloc),
        BlocProvider<CartBloc>.value(value: cart),
        BlocProvider<WishlistBloc>.value(value: wishlist),
        BlocProvider<AuthBloc>.value(value: auth),
      ],
      child: MaterialApp.router(theme: AppTheme.light, routerConfig: router),
    ));
    await tester.pumpAndSettle();
  }

  Future<void> choose(WidgetTester tester, String attr, String value) async {
    await tester.tap(find.byKey(keys.products.variantValue(attr, value)));
    await tester.pumpAndSettle();
  }

  OutlinedButton addToCart(WidgetTester tester) => tester.widget<OutlinedButton>(find.byKey(keys.products.addToCartButton));

  ElevatedButton buyNow(WidgetTester tester) => tester.widget<ElevatedButton>(
      find.ancestor(of: find.text(AppStrings.buyNow), matching: find.bySubtype<ElevatedButton>()));

  Finder cartBadge() =>
      find.descendant(of: find.byKey(keys.products.productDetailCartIconButton), matching: find.byType(Text));

  const hint = 'Select all options to continue';

  group('before every option is chosen (TC-102)', () {
    testWidgets('add to cart and buy now are off, and the page asks for the options', (tester) async {
      await pumpDetail(tester, tee());

      expect(addToCart(tester).onPressed, isNull);
      expect(buyNow(tester).onPressed, isNull);
      expect(find.text(hint), findsOneWidget);
    });

    testWidgets('the price is a "From" price, the lowest variant price', (tester) async {
      await pumpDetail(tester, tee());

      expect(find.text('From \$30.00'), findsOneWidget);
    });

    testWidgets('pressing the disabled button adds nothing, and the cart badge stays empty', (tester) async {
      await pumpDetail(tester, tee());

      await tester.tap(find.byKey(keys.products.addToCartButton), warnIfMissed: false);
      await tester.pumpAndSettle();

      expect(cart.state.items, isEmpty);
      expect(cartBadge(), findsNothing);
      verifyNever(() => remote.syncCart(any()));
    });

    testWidgets('choosing only some of the options does not unlock it', (tester) async {
      await pumpDetail(tester, tee());

      await choose(tester, 'Size', 'L');

      expect(addToCart(tester).onPressed, isNull);
      expect(buyNow(tester).onPressed, isNull);
      expect(find.text(hint), findsOneWidget);
    });
  });

  group('once every option is chosen', () {
    testWidgets('the buttons turn on, the hint goes, and the page shows that variant\'s price and stock',
        (tester) async {
      await pumpDetail(tester, tee());

      await choose(tester, 'Size', 'L');
      await choose(tester, 'Color', 'Red');

      expect(addToCart(tester).onPressed, isNotNull);
      expect(buyNow(tester).onPressed, isNotNull);
      expect(find.text(hint), findsNothing);
      expect(find.text('\$35.00'), findsOneWidget);
      expect(find.text('2 in stock'), findsOneWidget);
    });

    testWidgets('add to cart puts that variant in the cart and the badge shows 1', (tester) async {
      await pumpDetail(tester, tee());
      await choose(tester, 'Size', 'L');
      await choose(tester, 'Color', 'Red');

      await tester.tap(find.byKey(keys.products.addToCartButton));
      await tester.pumpAndSettle();

      final line = cart.state.items.single;
      expect(line.selectedVariant!.label, 'Size: L / Color: Red');
      expect(line.quantity, 1);
      expect(find.descendant(of: find.byKey(keys.products.productDetailCartIconButton), matching: find.text('1')),
          findsOneWidget);
    });

    testWidgets('the quantity chosen is the quantity added', (tester) async {
      await pumpDetail(tester, tee());
      await choose(tester, 'Size', 'L');
      await choose(tester, 'Color', 'Blue');
      await tester.tap(find.byIcon(Icons.add));
      await tester.tap(find.byIcon(Icons.add));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(keys.products.addToCartButton));
      await tester.pumpAndSettle();

      expect(cart.state.items.single.quantity, 3);
    });

    testWidgets('buy now adds the variant and opens the cart', (tester) async {
      await pumpDetail(tester, tee());
      await choose(tester, 'Size', 'M');
      await choose(tester, 'Color', 'Red');

      await tester.tap(find.text(AppStrings.buyNow));
      await tester.pumpAndSettle();

      expect(cart.state.items.single.selectedVariant!.label, 'Size: M / Color: Red');
      expect(find.text('Cart page'), findsOneWidget);
    });
  });

  group('the quantity follows the chosen variant', () {
    testWidgets('plus stops at that variant\'s stock, not the product\'s', (tester) async {
      await pumpDetail(tester, tee());
      await choose(tester, 'Size', 'L');
      await choose(tester, 'Color', 'Red'); // stock 2

      for (var i = 0; i < 4; i++) {
        await tester.tap(find.byIcon(Icons.add));
        await tester.pumpAndSettle();
      }
      await tester.tap(find.byKey(keys.products.addToCartButton));
      await tester.pumpAndSettle();

      expect(cart.state.items.single.quantity, 2);
    });

    testWidgets('choosing another option sets the quantity back to 1', (tester) async {
      await pumpDetail(tester, tee());
      await choose(tester, 'Size', 'L');
      await choose(tester, 'Color', 'Blue'); // stock 5
      await tester.tap(find.byIcon(Icons.add));
      await tester.tap(find.byIcon(Icons.add));
      await tester.pumpAndSettle();
      expect(find.text('3'), findsOneWidget);

      await choose(tester, 'Color', 'Red');

      expect(find.text('1'), findsOneWidget);
      expect(find.text('3'), findsNothing);
    });
  });

  group('an option with no stock', () {
    testWidgets('cannot be chosen: M + Blue is sold out, so Blue does nothing once M is chosen', (tester) async {
      await pumpDetail(tester, tee());
      await choose(tester, 'Size', 'M');

      await choose(tester, 'Color', 'Blue');

      expect(addToCart(tester).onPressed, isNull);
      expect(find.text(hint), findsOneWidget);
      expect(cart.state.items, isEmpty);
    });

    testWidgets('is drawn with a line through it', (tester) async {
      await pumpDetail(tester, tee());
      await choose(tester, 'Size', 'M');

      final blue = tester.widget<Text>(find.descendant(
          of: find.byKey(keys.products.variantValue('Color', 'Blue')), matching: find.text('Blue')));
      expect(blue.style!.decoration, TextDecoration.lineThrough);
    });

    testWidgets('does not block the same colour with another size', (tester) async {
      await pumpDetail(tester, tee());
      await choose(tester, 'Size', 'L');

      await choose(tester, 'Color', 'Blue');

      expect(addToCart(tester).onPressed, isNotNull);
    });
  });

  group('a product without options', () {
    testWidgets('can be added straight away, with no hint', (tester) async {
      await pumpDetail(tester, product(id: 'p1', name: 'Lamp', price: 20, stock: 5));

      expect(addToCart(tester).onPressed, isNotNull);
      expect(find.text(hint), findsNothing);

      await tester.tap(find.byKey(keys.products.addToCartButton));
      await tester.pumpAndSettle();

      expect(cart.state.items.single.selectedVariant, isNull);
    });

    testWidgets('with no stock cannot be added', (tester) async {
      await pumpDetail(tester, product(id: 'p1', name: 'Lamp', stock: 0));

      expect(addToCart(tester).onPressed, isNull);
      expect(buyNow(tester).onPressed, isNull);
    });
  });
}
