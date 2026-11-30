import 'package:bloc_test/bloc_test.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:toko_mart/features/wishlist/presentation/bloc/wishlist_bloc.dart';
import 'package:toko_mart/features/wishlist/presentation/bloc/wishlist_event.dart';
import 'package:toko_mart/features/wishlist/presentation/bloc/wishlist_state.dart';

import '../../support/shop_fixtures.dart';

// The mobile wishlist is kept in memory only (TC-086, TC-087).
void main() {
  final lamp = product(id: 'lamp');
  final desk = product(id: 'desk');

  group('toggling a product (TC-086)', () {
    blocTest<WishlistBloc, WishlistState>(
      'the first toggle adds the product',
      build: WishlistBloc.new,
      act: (bloc) => bloc.add(WishlistToggled(lamp)),
      expect: () => [WishlistState(items: [lamp])],
      verify: (bloc) => expect(bloc.state.contains('lamp'), isTrue),
    );

    blocTest<WishlistBloc, WishlistState>(
      'a second toggle of the same product removes it again',
      build: WishlistBloc.new,
      act: (bloc) => bloc
        ..add(WishlistToggled(lamp))
        ..add(WishlistToggled(lamp)),
      expect: () => [WishlistState(items: [lamp]), const WishlistState()],
      verify: (bloc) => expect(bloc.state.contains('lamp'), isFalse),
    );

    blocTest<WishlistBloc, WishlistState>(
      'removing one product keeps the others, in the order they were added',
      build: WishlistBloc.new,
      seed: () => WishlistState(items: [lamp, desk]),
      act: (bloc) => bloc.add(WishlistToggled(lamp)),
      expect: () => [WishlistState(items: [desk])],
    );

    blocTest<WishlistBloc, WishlistState>(
      'products are matched by id, so a changed copy of a saved product still removes it',
      build: WishlistBloc.new,
      seed: () => WishlistState(items: [lamp]),
      act: (bloc) => bloc.add(WishlistToggled(product(id: 'lamp', name: 'Renamed', price: 99))),
      expect: () => [const WishlistState()],
    );
  });

  group('clearing the wishlist (TC-087)', () {
    blocTest<WishlistBloc, WishlistState>(
      'empties it, as when the buyer signs out',
      build: WishlistBloc.new,
      seed: () => WishlistState(items: [lamp, desk]),
      act: (bloc) => bloc.add(const WishlistCleared()),
      expect: () => [const WishlistState()],
    );

    blocTest<WishlistBloc, WishlistState>(
      'a product added after clearing is saved again',
      build: WishlistBloc.new,
      seed: () => WishlistState(items: [lamp]),
      act: (bloc) => bloc
        ..add(const WishlistCleared())
        ..add(WishlistToggled(desk)),
      expect: () => [const WishlistState(), WishlistState(items: [desk])],
    );
  });

  test('a new bloc starts empty: nothing is stored between sessions', () {
    expect(WishlistBloc().state, const WishlistState());
  });
}
