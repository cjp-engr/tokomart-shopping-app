import 'dart:async';

import 'package:bloc_test/bloc_test.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:toko_mart/features/cart/data/cart_remote_datasource.dart';
import 'package:toko_mart/features/cart/domain/entities/cart_item_entity.dart';
import 'package:toko_mart/features/cart/presentation/bloc/cart_bloc.dart';
import 'package:toko_mart/features/cart/presentation/bloc/cart_event.dart';
import 'package:toko_mart/features/cart/presentation/bloc/cart_state.dart';

import '../../support/shop_fixtures.dart';

class MockCartRemote extends Mock implements CartRemoteDataSource {}

// The mobile cart (REQ-CART-01, REQ-CART-05, REQ-CART-07, REQ-CART-08, REQ-CART-09, REQ-INV-07;
// TC-077, TC-607, TC-614). The bloc keeps the lines in memory and pushes them to the server in the background.
void main() {
  late MockCartRemote remote;

  setUpAll(() => registerFallbackValue(<CartItemEntity>[]));

  setUp(() {
    remote = MockCartRemote();
    // The server answers with the lines it was sent, so the echo changes nothing in the state.
    when(() => remote.syncCart(any()))
        .thenAnswer((i) async => i.positionalArguments.first as List<CartItemEntity>);
  });

  CartBloc build() => CartBloc(remote);

  group('loading the cart after login (REQ-CART-08, TC-607)', () {
    blocTest<CartBloc, CartState>(
      'shows the lines the server holds',
      setUp: () => when(() => remote.getCart()).thenAnswer((_) async => [cartLine(quantity: 2)]),
      build: build,
      act: (bloc) => bloc.add(CartLoadRequested()),
      expect: () => [
        const CartState(syncStatus: CartSyncStatus.syncing),
        CartState(items: [cartLine(quantity: 2)]),
      ],
    );

    blocTest<CartBloc, CartState>(
      'keeps the lines it has and reports an error when the server cannot be reached',
      setUp: () => when(() => remote.getCart()).thenThrow(Exception('offline')),
      build: build,
      seed: () => CartState(items: [cartLine()]),
      act: (bloc) => bloc.add(CartLoadRequested()),
      expect: () => [
        CartState(items: [cartLine()], syncStatus: CartSyncStatus.syncing),
        CartState(items: [cartLine()], syncStatus: CartSyncStatus.error),
      ],
    );

    blocTest<CartBloc, CartState>(
      'a server update replaces the lines and clears the error',
      build: build,
      seed: () => CartState(items: [cartLine()], syncStatus: CartSyncStatus.error),
      act: (bloc) => bloc.add(CartServerUpdated([cartLine(quantity: 4)])),
      expect: () => [CartState(items: [cartLine(quantity: 4)])],
    );
  });

  group('adding a line (TC-077)', () {
    blocTest<CartBloc, CartState>(
      'adds a new line, selected for checkout',
      build: build,
      act: (bloc) => bloc.add(CartItemAdded(product: product(stock: 5), quantity: 2)),
      expect: () => [CartState(items: [cartLine(quantity: 2)])],
      verify: (bloc) => expect(bloc.state.items.single.isSelected, isTrue),
    );

    blocTest<CartBloc, CartState>(
      'caps a new line at the stock (TC-614)',
      build: build,
      act: (bloc) => bloc.add(CartItemAdded(product: product(stock: 5), quantity: 9)),
      verify: (bloc) => expect(bloc.state.items.single.quantity, 5),
    );

    blocTest<CartBloc, CartState>(
      'adds at least one, even when asked for 0 or less',
      build: build,
      act: (bloc) => bloc.add(CartItemAdded(product: product(), quantity: 0)),
      verify: (bloc) => expect(bloc.state.items.single.quantity, 1),
    );

    blocTest<CartBloc, CartState>(
      'ignores a product with no stock: no line, no server call',
      build: build,
      act: (bloc) => bloc.add(CartItemAdded(product: product(stock: 0))),
      expect: () => <CartState>[],
      verify: (_) => verifyNever(() => remote.syncCart(any())),
    );

    blocTest<CartBloc, CartState>(
      'adds to the quantity of the line it already has, one below the stock (TC-614)',
      build: build,
      seed: () => CartState(items: [cartLine(quantity: 3)]),
      act: (bloc) => bloc.add(CartItemAdded(product: product(stock: 5), quantity: 1)),
      verify: (bloc) => expect(bloc.state.items.single.quantity, 4),
    );

    blocTest<CartBloc, CartState>(
      'stops the sum at the stock, and never goes past it (TC-614)',
      build: build,
      seed: () => CartState(items: [cartLine(quantity: 3)]),
      act: (bloc) => bloc
        ..add(CartItemAdded(product: product(stock: 5), quantity: 2))
        ..add(CartItemAdded(product: product(stock: 5), quantity: 3)),
      verify: (bloc) => expect(bloc.state.items.single.quantity, 5),
    );

    blocTest<CartBloc, CartState>(
      'keeps two variants of one product as two lines, each capped by its own stock',
      build: build,
      act: (bloc) => bloc
        ..add(CartItemAdded(product: product(stock: 0), quantity: 3, selectedVariant: variant(size: 'M', stock: 2)))
        ..add(CartItemAdded(product: product(stock: 0), quantity: 3, selectedVariant: variant(size: 'L', stock: 4))),
      verify: (bloc) => expect(bloc.state.items.map((i) => i.quantity), [2, 3]),
    );

    blocTest<CartBloc, CartState>(
      'merges the same variant into one line',
      build: build,
      seed: () => CartState(items: [cartLine(p: product(stock: 0), v: variant(size: 'M', stock: 3))]),
      act: (bloc) => bloc.add(CartItemAdded(product: product(stock: 0), selectedVariant: variant(size: 'M', stock: 3))),
      verify: (bloc) {
        expect(bloc.state.items, hasLength(1));
        expect(bloc.state.items.single.quantity, 2);
      },
    );

    blocTest<CartBloc, CartState>(
      'sends the new lines to the server in the background',
      build: build,
      act: (bloc) => bloc.add(CartItemAdded(product: product(), quantity: 2)),
      verify: (_) {
        final sent = verify(() => remote.syncCart(captureAny())).captured.single as List<CartItemEntity>;
        expect(sent.single.quantity, 2);
      },
    );

    blocTest<CartBloc, CartState>(
      'keeps the local lines when the background sync fails, with no error reaching the app',
      // The real datasource is async, so a failure is a rejected future, not a synchronous throw.
      setUp: () => when(() => remote.syncCart(any())).thenAnswer((_) async => throw Exception('offline')),
      build: build,
      act: (bloc) => bloc.add(CartItemAdded(product: product())),
      verify: (bloc) => expect(bloc.state.items, hasLength(1)),
      errors: () => <Matcher>[],
    );
  });

  group('changing a quantity (TC-077, TC-614)', () {
    blocTest<CartBloc, CartState>(
      'sets the quantity and leaves the other lines alone',
      build: build,
      seed: () => CartState(items: [cartLine(p: product(id: 'a', stock: 9)), cartLine(p: product(id: 'b', stock: 9), quantity: 2)]),
      act: (bloc) => bloc.add(CartItemQuantityChanged('a', 4)),
      verify: (bloc) => expect(bloc.state.items.map((i) => i.quantity), [4, 2]),
    );

    for (final c in [(3, 3), (4, 4), (5, 4), (99, 4)]) {
      blocTest<CartBloc, CartState>(
        'caps ${c.$1} at a stock of 4 (stock − 1, stock, stock + 1, far above): ${c.$2}',
        build: build,
        seed: () => CartState(items: [cartLine(p: product(stock: 4))]),
        act: (bloc) => bloc.add(CartItemQuantityChanged('p1', c.$1)),
        verify: (bloc) => expect(bloc.state.items.single.quantity, c.$2),
      );
    }

    blocTest<CartBloc, CartState>(
      'caps a variant line by the variant stock, not the product stock',
      build: build,
      seed: () => CartState(items: [cartLine(p: product(stock: 50), v: variant(stock: 2))]),
      act: (bloc) => bloc.add(CartItemQuantityChanged('p1', 9, variantLabel: variant().label)),
      verify: (bloc) => expect(bloc.state.items.single.quantity, 2),
    );

    blocTest<CartBloc, CartState>(
      'a quantity of 0 or less removes the line',
      build: build,
      seed: () => CartState(items: [cartLine(quantity: 2), cartLine(p: product(id: 'b'))]),
      act: (bloc) => bloc.add(CartItemQuantityChanged('p1', 0)),
      verify: (bloc) => expect(bloc.state.items.map((i) => i.product.id), ['b']),
    );

    blocTest<CartBloc, CartState>(
      'without a variant label it changes the plain line, not the variant line of the same product',
      build: build,
      seed: () => CartState(items: [cartLine(p: product(stock: 9)), cartLine(p: product(stock: 9), v: variant(stock: 9))]),
      act: (bloc) => bloc.add(CartItemQuantityChanged('p1', 5)),
      verify: (bloc) => expect(bloc.state.items.map((i) => i.quantity), [5, 1]),
    );
  });

  // Fixed 2026-11-30: a line whose stock dropped to 0 (the server can send that in CartServerUpdated)
  // made `quantity.clamp(1, effectiveStock)` run with a minimum above the maximum and throw
  // ArgumentError. A sold-out line is now left as it is, as add already ignores a stock-0 product.
  test(
    'a quantity change on a line that has sold out raises no error and leaves the line as it is',
    () async {
      final errors = <Object>[];
      late CartBloc bloc;
      await runZonedGuarded(() async {
        bloc = build();
        addTearDown(bloc.close);
        bloc.add(CartServerUpdated([cartLine(p: product(stock: 0), quantity: 2)]));
        await bloc.stream.first;
        bloc.add(CartItemQuantityChanged('p1', 3));
        await Future<void>.delayed(const Duration(milliseconds: 20));
      }, (e, _) => errors.add(e));

      expect(errors, isEmpty);
      expect(bloc.state.items.single.quantity, 2);
    },
  );

  blocTest<CartBloc, CartState>(
    'a sold-out variant line is left as it is, and the other variant still changes',
    build: build,
    seed: () => CartState(items: [
      cartLine(v: variant(size: 'M', stock: 0), quantity: 2),
      cartLine(v: variant(size: 'L', stock: 5), quantity: 1),
    ]),
    act: (bloc) => bloc
      ..add(CartItemQuantityChanged('p1', 3, variantLabel: variant(size: 'M').label))
      ..add(CartItemQuantityChanged('p1', 3, variantLabel: variant(size: 'L').label)),
    verify: (bloc) => expect(bloc.state.items.map((i) => i.quantity), [2, 3]),
  );

  // The server tells the line the buyer checked out with from a line added again later by the id the app made for
  // it (docs/features/cart-checkout/order-placement-recovery.md). The apps send the whole cart on every change.
  group('line ids', () {
    /// The ids of the lines in the last list the bloc sent to the server.
    List<String?> lastSentIds() =>
        (verify(() => remote.syncCart(captureAny())).captured.last as List<CartItemEntity>).map((i) => i.cartLineId).toList();

    test('a new line gets an id, and every line its own', () async {
      final bloc = build();
      bloc.add(CartItemAdded(product: product(stock: 5)));
      bloc.add(CartItemAdded(product: product(id: 'b', stock: 5)));
      await pumpEventQueue();

      final ids = bloc.state.items.map((i) => i.cartLineId).toList();
      expect(ids, everyElement(isNotNull));
      expect(ids.toSet(), hasLength(2));
      await bloc.close();
    });

    test('a quantity change, a selection and more of the same product keep the id of the line', () async {
      final bloc = build();
      bloc.add(CartItemAdded(product: product(stock: 5)));
      await pumpEventQueue();
      final id = bloc.state.items.single.cartLineId;

      bloc.add(CartItemQuantityChanged('p1', 3));
      bloc.add(CartItemSelectionChanged('p1', isSelected: false));
      bloc.add(CartItemAdded(product: product(stock: 5)));
      await pumpEventQueue();

      expect(bloc.state.items.single.cartLineId, id);
      expect(bloc.state.items.single.quantity, 4);
      await bloc.close();
    });

    test('a line that is removed and added again has a different id, and the server is sent that id', () async {
      final bloc = build();
      bloc.add(CartItemAdded(product: product(stock: 5), quantity: 2));
      await pumpEventQueue();
      final original = bloc.state.items.single.cartLineId;

      bloc.add(CartItemRemoved('p1'));
      bloc.add(CartItemAdded(product: product(stock: 5)));
      await pumpEventQueue();

      expect(bloc.state.items.single.cartLineId, isNot(original));
      expect(bloc.state.items.single.quantity, 1);
      expect(lastSentIds(), [bloc.state.items.single.cartLineId]);
      await bloc.close();
    });
  });

  group('removing, selecting and clearing', () {
    blocTest<CartBloc, CartState>(
      'removes one line and keeps the others',
      build: build,
      seed: () => CartState(items: [cartLine(), cartLine(p: product(id: 'b'))]),
      act: (bloc) => bloc.add(CartItemRemoved('p1')),
      verify: (bloc) => expect(bloc.state.items.map((i) => i.product.id), ['b']),
    );

    blocTest<CartBloc, CartState>(
      'removes only the variant line when a variant label is given',
      build: build,
      seed: () => CartState(items: [cartLine(v: variant(size: 'M')), cartLine(v: variant(size: 'L'))]),
      act: (bloc) => bloc.add(CartItemRemoved('p1', variantLabel: variant(size: 'M').label)),
      verify: (bloc) => expect(bloc.state.items.single.selectedVariant!.label, variant(size: 'L').label),
    );

    blocTest<CartBloc, CartState>(
      'unchecks and checks a line for checkout (REQ-CART-05)',
      build: build,
      seed: () => CartState(items: [cartLine(), cartLine(p: product(id: 'b'))]),
      act: (bloc) => bloc
        ..add(CartItemSelectionChanged('p1', isSelected: false))
        ..add(CartItemSelectionChanged('b', isSelected: false))
        ..add(CartItemSelectionChanged('b', isSelected: true)),
      verify: (bloc) => expect(bloc.state.items.map((i) => i.isSelected), [false, true]),
    );

    blocTest<CartBloc, CartState>(
      'clearing empties the cart in memory and does not touch the server cart (REQ-CART-09)',
      build: build,
      seed: () => CartState(items: [cartLine()]),
      act: (bloc) => bloc.add(CartCleared()),
      expect: () => [const CartState()],
      verify: (_) {
        verifyNever(() => remote.syncCart(any()));
        verifyNever(() => remote.clearCart());
      },
    );

    blocTest<CartBloc, CartState>(
      'checked-out lines leave the cart, and the other lines stay (REQ-CART-07)',
      build: build,
      seed: () => CartState(items: [cartLine(p: product(id: 'a')), cartLine(p: product(id: 'b'))]),
      act: (bloc) => bloc.add(CartItemsCheckedOut(const {'a'})),
      verify: (bloc) => expect(bloc.state.items.map((i) => i.product.id), ['b']),
    );

    blocTest<CartBloc, CartState>(
      'checking out one variant of a product leaves its other variant in the cart (REQ-CART-07)',
      build: build,
      seed: () => CartState(items: [
        cartLine(p: product(id: 'a', stock: 0), v: variant(size: 'M')),
        cartLine(p: product(id: 'a', stock: 0), v: variant(size: 'L')),
        cartLine(p: product(id: 'b')),
      ]),
      act: (bloc) => bloc.add(CartItemsCheckedOut(const {'a|Size: M', 'b'})),
      verify: (bloc) => expect(bloc.state.items.map((i) => i.lineKey), ['a|Size: L']),
    );
  });

  group('the totals', () {
    test('count lines and units, and add up the price after the discount', () {
      final state = CartState(items: [
        cartLine(p: product(price: 20), quantity: 2),
        cartLine(p: product(id: 'b', price: 100), v: variant(price: 100, discount: 10), quantity: 1),
      ]);
      expect(state.itemCount, 2);
      expect(state.totalQuantity, 3);
      expect(state.subtotal, closeTo(130, 1e-9)); // 2 x 20, then 100 less 10%
    });

    test('an empty cart is 0', () {
      const state = CartState();
      expect([state.itemCount, state.totalQuantity, state.subtotal], [0, 0, 0]);
    });
  });
}
