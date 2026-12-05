import 'dart:async';

import 'package:bloc_test/bloc_test.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:mocktail/mocktail.dart';
import 'package:toko_mart/core/theme/app_theme.dart';
import 'package:toko_mart/features/auth/presentation/bloc/auth_bloc.dart';
import 'package:toko_mart/features/auth/presentation/bloc/auth_state.dart';
import 'package:toko_mart/features/cart/domain/entities/cart_item_entity.dart';
import 'package:toko_mart/features/cart/presentation/bloc/cart_bloc.dart';
import 'package:toko_mart/features/products/domain/entities/product_entity.dart';
import 'package:toko_mart/features/products/presentation/bloc/product_bloc.dart';
import 'package:toko_mart/features/products/presentation/screens/products_screen.dart';
import 'package:toko_mart/features/wishlist/presentation/bloc/wishlist_bloc.dart';
import 'package:toko_mart/keys.dart';

import '../../support/load_app_fonts.dart';
import '../../support/product_detail_harness.dart' show MockAuthBloc, MockCartRemote, MockProductRepository;
import '../../support/shop_fixtures.dart';

// Scrolling the mobile product list loads the next page (REQ-CAT-11; TC-622, TC-623). The bloc rules (20 per
// page, a short page is the last one) are in product_bloc_paging_test.dart; this file checks what the screen
// does with them: when it asks for the next page, the spinner while it waits, and the cards that appear.
void main() {
  late MockProductRepository repo;
  late MockCartRemote remote;
  // The pages the screen has asked for, in order.
  late List<int> asked;

  setUpAll(() async {
    registerFallbackValue(<CartItemEntity>[]);
    await loadAppFonts();
  });

  setUp(() {
    asked = [];
    repo = MockProductRepository();
    remote = MockCartRemote();
    when(() => remote.getCart()).thenAnswer((_) async => []);
    when(() => remote.syncCart(any())).thenAnswer((i) async => i.positionalArguments.first as List<CartItemEntity>);
    when(() => repo.getCategories()).thenAnswer((_) async => <String>[]);
  });

  /// [count] products named "Item <first>" .. "Item <first + count - 1>".
  List<ProductEntity> items(int first, int count) =>
      List.generate(count, (i) => product(id: 'p${first + i}', name: 'Item ${first + i}', sellerId: 's1'));

  /// Answers a request for page [n] with [result]: a list, a Future the test completes later, or an error text.
  void servePage(int n, Object result) {
    when(() => repo.getProducts(
          search: any(named: 'search'),
          category: any(named: 'category'),
          sort: any(named: 'sort'),
          page: n,
          limit: any(named: 'limit'),
        )).thenAnswer((_) async {
      asked.add(n);
      if (result is String) throw result;
      return result is Future ? await result : result as List<ProductEntity>;
    });
  }

  /// A page-2 answer the test completes by hand. It is completed at the end of the test if the test did not,
  /// so a failing test cannot leave the bloc waiting forever.
  Completer<List<ProductEntity>> heldPage() {
    final c = Completer<List<ProductEntity>>();
    addTearDown(() {
      if (!c.isCompleted) c.complete(<ProductEntity>[]);
    });
    return c;
  }

  int pagesAskedFor(int n) => asked.where((p) => p == n).length;

  Future<void> openList(WidgetTester tester) async {
    final productBloc = ProductBloc(repo);
    final cart = CartBloc(remote);
    final wishlist = WishlistBloc();
    final auth = MockAuthBloc();
    whenListen(auth, const Stream<AuthState>.empty(),
        initialState: AuthState(status: AuthStatus.authenticated, user: user()));
    for (final close in [productBloc.close, cart.close, wishlist.close]) {
      addTearDown(close);
    }
    // A phone-sized screen, so 20 products are well beyond one screen.
    tester.view.physicalSize = const Size(411, 823);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final router = GoRouter(routes: [
      GoRoute(path: '/', builder: (_, __) => const ProductsScreen()),
      GoRoute(path: '/cart', builder: (_, __) => const Scaffold(body: Text('Cart page'))),
      GoRoute(path: '/products/:id', builder: (_, __) => const Scaffold(body: Text('Product page'))),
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

  ScrollPosition scrollPosition(WidgetTester tester) =>
      tester.state<ScrollableState>(find.descendant(of: find.byKey(keys.products.productList), matching: find.byType(Scrollable))).position;

  /// Scrolls so that [distance] pixels of the list are still below the screen.
  Future<void> scrollToWithin(WidgetTester tester, double distance) async {
    final position = scrollPosition(tester);
    position.jumpTo(position.maxScrollExtent - distance);
    await tester.pump();
  }

  Finder card(int n) => find.byKey(keys.products.productCard('Item $n'));
  Finder spinner() => find.byKey(keys.products.loadMoreSpinner);

  group('scrolling to the bottom loads more products (TC-622)', () {
    testWidgets('page 1 shows the first products, no spinner, and has not asked for page 2', (tester) async {
      servePage(1, items(0, 20));
      await openList(tester);

      expect(card(0), findsOneWidget);
      expect(spinner(), findsNothing);
      expect(pagesAskedFor(2), 0);
    });

    testWidgets('reaching the bottom asks for page 2 with a limit of 20, and its products appear', (tester) async {
      servePage(1, items(0, 20));
      servePage(2, items(20, 20));
      await openList(tester);

      await scrollToWithin(tester, 0);
      await tester.pumpAndSettle();

      verify(() => repo.getProducts(
            search: any(named: 'search'),
            category: any(named: 'category'),
            sort: any(named: 'sort'),
            page: 2,
            limit: 20,
          )).called(1);
      // The list is built as you scroll, so go to the end to see the last card of page 2.
      await scrollToWithin(tester, 0);
      await tester.pumpAndSettle();
      expect(card(39), findsOneWidget);
    });

    testWidgets('after the next page is added, the first page is still there', (tester) async {
      servePage(1, items(0, 20));
      servePage(2, items(20, 20));
      await openList(tester);
      await scrollToWithin(tester, 0);
      await tester.pumpAndSettle();

      scrollPosition(tester).jumpTo(0);
      await tester.pumpAndSettle();

      expect(card(0), findsOneWidget);
      expect(find.byType(ErrorWidget), findsNothing);
    });

    testWidgets('it asks when the bottom is 250 pixels away, but not when it is 400 pixels away', (tester) async {
      servePage(1, items(0, 20));
      servePage(2, items(20, 20));
      await openList(tester);

      await scrollToWithin(tester, 400);
      expect(pagesAskedFor(2), 0);

      await scrollToWithin(tester, 250);
      await tester.pumpAndSettle();
      expect(pagesAskedFor(2), 1);
    });

    testWidgets('keeps asking for the next page as the buyer reaches each new bottom', (tester) async {
      servePage(1, items(0, 20));
      servePage(2, items(20, 20));
      servePage(3, items(40, 5));
      await openList(tester);

      await scrollToWithin(tester, 0);
      await tester.pumpAndSettle();
      await scrollToWithin(tester, 0);
      await tester.pumpAndSettle();

      expect(pagesAskedFor(3), 1);
      // Page 3 is added below, so go to the new end to see its last card.
      await scrollToWithin(tester, 0);
      await tester.pumpAndSettle();
      expect(card(44), findsOneWidget);
    });

    testWidgets('a short last page ends the paging: scrolling to the bottom again asks for nothing more', (tester) async {
      servePage(1, items(0, 20));
      servePage(2, items(20, 7));
      await openList(tester);
      await scrollToWithin(tester, 0);
      await tester.pumpAndSettle();

      await scrollToWithin(tester, 0);
      await tester.pumpAndSettle();
      await scrollToWithin(tester, 0);
      await tester.pumpAndSettle();

      expect(pagesAskedFor(3), 0);
      expect(card(26), findsOneWidget);
      expect(spinner(), findsNothing);
    });

    testWidgets('fewer than 20 products on page 1: scrolling to the bottom asks for nothing more', (tester) async {
      servePage(1, items(0, 8));
      await openList(tester);

      await scrollToWithin(tester, 0);
      await tester.pumpAndSettle();

      expect(pagesAskedFor(2), 0);
      expect(card(7), findsOneWidget);
    });

    testWidgets('when page 2 fails, the products already shown stay, with no error screen and no spinner',
        (tester) async {
      servePage(1, items(0, 20));
      servePage(2, 'Server error');
      await openList(tester);

      await scrollToWithin(tester, 0);
      await tester.pumpAndSettle();
      scrollPosition(tester).jumpTo(0);
      await tester.pumpAndSettle();

      expect(card(0), findsOneWidget);
      expect(spinner(), findsNothing);
      expect(find.text('Server error'), findsNothing);
      expect(find.byKey(keys.products.productList), findsOneWidget);
    });

    testWidgets('after a failed page 2, scrolling to the bottom again tries once more', (tester) async {
      servePage(1, items(0, 20));
      var attempts = 0;
      when(() => repo.getProducts(
            search: any(named: 'search'),
            category: any(named: 'category'),
            sort: any(named: 'sort'),
            page: 2,
            limit: any(named: 'limit'),
          )).thenAnswer((_) async {
        attempts++;
        if (attempts == 1) throw 'Server error';
        return items(20, 20);
      });
      await openList(tester);
      await scrollToWithin(tester, 0);
      await tester.pumpAndSettle();

      await scrollToWithin(tester, 400);
      await scrollToWithin(tester, 0);
      await tester.pumpAndSettle();
      await scrollToWithin(tester, 0);
      await tester.pumpAndSettle();

      expect(attempts, 2);
      expect(card(39), findsOneWidget);
    });
  });

  group('the loading spinner while the next page is fetched (TC-623)', () {
    testWidgets('no spinner on the first page', (tester) async {
      servePage(1, items(0, 20));
      await openList(tester);

      expect(spinner(), findsNothing);
    });

    testWidgets('the spinner shows below the products while page 2 is on its way, and goes when it arrives',
        (tester) async {
      final page2 = heldPage();
      servePage(1, items(0, 20));
      servePage(2, page2.future);
      await openList(tester);

      await scrollToWithin(tester, 0);
      await tester.pump(const Duration(milliseconds: 100));

      expect(spinner(), findsOneWidget);
      expect(card(39), findsNothing);

      page2.complete(items(20, 20));
      await tester.pumpAndSettle();

      expect(spinner(), findsNothing);
    });

    testWidgets('scrolling again while page 2 is still loading shows one spinner and asks only once',
        (tester) async {
      final page2 = heldPage();
      servePage(1, items(0, 20));
      servePage(2, page2.future);
      await openList(tester);

      await scrollToWithin(tester, 0);
      await tester.pump(const Duration(milliseconds: 100));
      await scrollToWithin(tester, 100);
      await scrollToWithin(tester, 0);
      await tester.pump(const Duration(milliseconds: 100));

      expect(spinner(), findsOneWidget);
      expect(pagesAskedFor(2), 1);

      page2.complete(items(20, 20));
      await tester.pumpAndSettle();
    });

    testWidgets('the spinner goes away when page 2 fails', (tester) async {
      final page2 = heldPage();
      servePage(1, items(0, 20));
      servePage(2, page2.future);
      await openList(tester);
      await scrollToWithin(tester, 0);
      await tester.pump(const Duration(milliseconds: 100));
      expect(spinner(), findsOneWidget);

      page2.completeError('Server error');
      await tester.pumpAndSettle();

      expect(spinner(), findsNothing);
    });
  });
}
