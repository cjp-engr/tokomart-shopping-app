import 'package:bloc_test/bloc_test.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:mocktail/mocktail.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:toko_mart/core/constants/app_strings.dart';
import 'package:toko_mart/core/theme/app_theme.dart';
import 'package:toko_mart/features/auth/domain/entities/user_entity.dart';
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

import 'load_app_fonts.dart';
import 'shop_fixtures.dart';

class MockProductRepository extends Mock implements ProductRepository {}

class MockCartRemote extends Mock implements CartRemoteDataSource {}

class MockAuthBloc extends MockBloc<AuthEvent, AuthState> implements AuthBloc {}

/// The "Add to cart" button on the product page.
OutlinedButton addToCart(WidgetTester tester) =>
    tester.widget<OutlinedButton>(find.byKey(keys.products.addToCartButton));

/// The "Buy now" button on the product page.
ElevatedButton buyNow(WidgetTester tester) => tester.widget<ElevatedButton>(
    find.ancestor(of: find.text(AppStrings.buyNow), matching: find.bySubtype<ElevatedButton>()));

/// Whatever is drawn on the cart icon in the app bar: the count, or nothing when the cart is empty.
Finder cartBadge() =>
    find.descendant(of: find.byKey(keys.products.productDetailCartIconButton), matching: find.byType(Text));

/// Puts the mobile product page on screen for widget tests.
///
/// The real ProductBloc, CartBloc and WishlistBloc run against mocked repositories, a mocked AuthBloc
/// holds the signed-in user, and a small router stands in for "/cart" and "/seller/edit/:id". Use:
///
///     final page = ProductDetailHarness();
///     setUpAll(ProductDetailHarness.setUpAll);
///     setUp(page.setUp);
///     ... await page.pump(tester, someProduct);
class ProductDetailHarness {
  late MockProductRepository repo;
  late MockCartRemote remote;
  late CartBloc cart;

  /// Registers the fallback value mocktail needs and loads the app font. Call it in `setUpAll`.
  static Future<void> setUpAll() async {
    registerFallbackValue(<CartItemEntity>[]);
    await loadAppFonts();
  }

  /// Call it in `setUp`.
  void setUp() {
    // The reviews section reads the saved login from storage and then fails to reach a server.
    SharedPreferences.setMockInitialValues({});
    repo = MockProductRepository();
    remote = MockCartRemote();
    when(() => remote.getCart()).thenAnswer((_) async => []);
    when(() => remote.syncCart(any())).thenAnswer((i) async => i.positionalArguments.first as List<CartItemEntity>);
  }

  /// Opens the page for [p] as [viewer] (a buyer by default). [hideEditButton] is what the router passes
  /// for "?hideEdit=1".
  Future<void> pump(
    WidgetTester tester,
    ProductEntity p, {
    UserEntity? viewer,
    bool hideEditButton = false,
  }) async {
    when(() => repo.getProduct(p.id)).thenAnswer((_) async => p);
    final productBloc = ProductBloc(repo);
    cart = CartBloc(remote);
    final wishlist = WishlistBloc();
    final auth = MockAuthBloc();
    whenListen(auth, const Stream<AuthState>.empty(),
        initialState: AuthState(status: AuthStatus.authenticated, user: viewer ?? user()));
    for (final close in [productBloc.close, cart.close, wishlist.close]) {
      addTearDown(close);
    }
    // A tall screen, so the whole page and the bottom bar are on screen without scrolling.
    tester.view.physicalSize = const Size(800, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final router = GoRouter(initialLocation: '/products/${p.id}', routes: [
      GoRoute(
        path: '/products/:id',
        builder: (_, s) => ProductDetailScreen(productId: s.pathParameters['id']!, hideEditButton: hideEditButton),
      ),
      GoRoute(path: '/cart', builder: (_, __) => const Scaffold(body: Text('Cart page'))),
      GoRoute(path: '/seller/edit/:id', builder: (_, __) => const Scaffold(body: Text('Edit page'))),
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
}
